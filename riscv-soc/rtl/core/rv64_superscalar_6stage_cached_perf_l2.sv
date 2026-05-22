// ============================================================================
// Compatibility wrapper: perf top-level now already includes unified L2.
// ============================================================================

module rv64_superscalar_6stage_cached_perf_l2 #(
    parameter logic [63:0] RESET_PC = 64'h0,
    parameter logic [63:0] HART_ID  = 64'h0
) (
    input  logic         clk,
    input  logic         rst_n,
`ifdef RV64_ENABLE_EXTERNAL_IRQ
    input  logic         external_irq,
    input  logic         timer_irq,
    input  logic         software_irq,
`endif
    input  logic         cache_inv_valid,
    input  logic [63:0]  cache_inv_addr,
    output logic         cache_inv_ready,
    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready
);

    rv64_superscalar_6stage_cached_perf #(
        .RESET_PC(RESET_PC),
        .HART_ID(HART_ID)
    ) u_perf_top (
        .clk(clk),
        .rst_n(rst_n),
`ifdef RV64_ENABLE_EXTERNAL_IRQ
        .external_irq(external_irq),
        .timer_irq(timer_irq),
        .software_irq(software_irq),
`endif
        .cache_inv_valid(cache_inv_valid),
        .cache_inv_addr(cache_inv_addr),
        .cache_inv_ready(cache_inv_ready),
        .mem_araddr(mem_araddr),
        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_rdata(mem_rdata),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_awaddr(mem_awaddr),
        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_bvalid(mem_bvalid),
        .mem_bready(mem_bready)
    );

endmodule
