// ============================================================================
// SoC Top with Security Island - Minimal Example
// ============================================================================
// Memory map:
//   0x0000_0000 - 0x7FFF_FFFF: SRAM (via security island)
//   0x6000_0000 - 0x6000_FFFF: UART (direct)
//   0x6004_0000 - 0x6004_FFFF: Timer (direct)
// ============================================================================
module soc_top_with_security #(
    parameter RESET_VECTOR = 32'h0000_0000
)(
    input  logic clk,
    input  logic rst_n,
    input  logic uart_rx,
    output logic uart_tx
);

    // CPU data bus
    logic [31:0] cpu_d_araddr, cpu_d_awaddr, cpu_d_rdata, cpu_d_wdata;
    logic        cpu_d_arvalid, cpu_d_awvalid, cpu_d_arready, cpu_d_awready;
    logic        cpu_d_rvalid, cpu_d_wvalid, cpu_d_rready, cpu_d_wready;
    logic [3:0]  cpu_d_wstrb;
    logic        cpu_d_bvalid, cpu_d_bready;

    // Security island to SRAM
    logic [31:0] sec_araddr, sec_awaddr, sec_rdata, sec_wdata;
    logic        sec_arvalid, sec_awvalid, sec_arready, sec_awready;
    logic        sec_rvalid, sec_wvalid, sec_rready, sec_wready;
    logic [3:0]  sec_wstrb;
    logic        sec_bvalid, sec_bready;

    // Address decode: UART=0x6000_xxxx, Timer=0x6004_xxxx, else=Memory
    logic sel_mem, sel_uart, sel_timer;
    assign sel_uart  = (cpu_d_araddr[31:16] == 16'h6000) || (cpu_d_awaddr[31:16] == 16'h6000);
    assign sel_timer = (cpu_d_araddr[31:16] == 16'h6004) || (cpu_d_awaddr[31:16] == 16'h6004);
    assign sel_mem   = !sel_uart && !sel_timer;

    // Security island wrapper (AXI to AXI with ACL check)
    security_island_axi u_security (
        .clk(clk),
        .rst_n(rst_n),
        .s_araddr(sel_mem ? cpu_d_araddr : 32'h0),
        .s_arvalid(sel_mem && cpu_d_arvalid),
        .s_arready(cpu_d_arready),
        .s_rdata(cpu_d_rdata),
        .s_rvalid(cpu_d_rvalid),
        .s_rready(sel_mem && cpu_d_rready),
        .s_awaddr(sel_mem ? cpu_d_awaddr : 32'h0),
        .s_awvalid(sel_mem && cpu_d_awvalid),
        .s_awready(cpu_d_awready),
        .s_wdata(cpu_d_wdata),
        .s_wstrb(cpu_d_wstrb),
        .s_wvalid(sel_mem && cpu_d_wvalid),
        .s_wready(cpu_d_wready),
        .s_bvalid(cpu_d_bvalid),
        .s_bready(sel_mem && cpu_d_bready),
        .m_araddr(sec_araddr),
        .m_arvalid(sec_arvalid),
        .m_arready(sec_arready),
        .m_rdata(sec_rdata),
        .m_rvalid(sec_rvalid),
        .m_rready(sec_rready),
        .m_awaddr(sec_awaddr),
        .m_awvalid(sec_awvalid),
        .m_awready(sec_awready),
        .m_wdata(sec_wdata),
        .m_wstrb(sec_wstrb),
        .m_wvalid(sec_wvalid),
        .m_wready(sec_wready),
        .m_bvalid(sec_bvalid),
        .m_bready(sec_bready)
    );

endmodule
