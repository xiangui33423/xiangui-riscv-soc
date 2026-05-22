// ============================================================================
// Simple MMIO peripheral subsystem for NoC-enabled node-level simulation.
// ----------------------------------------------------------------------------
// Decodes fixed address windows and routes to UART / mailbox / host-status.
// Separate read and write request paths are provided to match the MMIO bridge in
// l2_cpu_noc_mailbox_node.
// ============================================================================

`include "rtl/noc/security_subsystem_programmable.sv"

module mmio_noc_subsystem
    import noc_pkg::*;
#(
    parameter logic [7:0] NODE_ADDR     = 8'h00,
    parameter logic [7:0] RESET_TX_DEST = 8'h00,
    parameter bit ENABLE_GPU = 1'b0,
    parameter bit UART_ENABLE_CONSOLE_OUTPUT = 1'b1,
    parameter bit UART_FLUSH_CONSOLE_OUTPUT  = 1'b1,
    parameter logic [63:0] TIMER_MTIME_STEP = 64'd1,
    parameter logic [31:0] UART_BASE    = 32'h6000_0000,
    parameter logic [31:0] MBOX_BASE    = 32'h6001_0000,
    parameter logic [31:0] HOST_BASE    = 32'h6002_0000,
    parameter logic [31:0] SECURITY_BASE = 32'h6010_0000,
    parameter logic [31:0] GPU_BASE     = 32'h6005_0000,
    parameter logic [31:0] PLIC_BASE    = 32'h6008_0000,
    parameter logic [31:0] TIMER_BASE   = 32'h6004_0000,
    parameter logic [31:0] REGION_SIZE  = 32'h0000_0100,
    parameter logic [31:0] PLIC_REGION_SIZE = 32'h0021_1000,
    parameter logic [31:0] TIMER_REGION_SIZE = 32'h0001_0000
)(
    input  logic        clk,
    input  logic        rst_n,

    input  logic        rd_req,
    input  logic [31:0] rd_addr,
    output logic [31:0] rd_data,
    output logic        rd_ack,

    input  logic        wr_req,
    input  logic [31:0] wr_addr,
    input  logic [31:0] wr_data,
    output logic        wr_ack,

    output logic        host_done,
    output logic [31:0] host_status,
    output logic        mailbox_irq,
    output logic        external_irq,
    output logic        timer_irq,
    output logic        software_irq,

    output logic [63:0]  gpu_mem_araddr,
    output logic         gpu_mem_arvalid,
    input  logic         gpu_mem_arready,
    input  logic [127:0] gpu_mem_rdata,
    input  logic         gpu_mem_rvalid,
    output logic         gpu_mem_rready,
    output logic [63:0]  gpu_mem_awaddr,
    output logic         gpu_mem_awvalid,
    input  logic         gpu_mem_awready,
    output logic [127:0] gpu_mem_wdata,
    output logic [15:0]  gpu_mem_wstrb,
    output logic         gpu_mem_wvalid,
    input  logic         gpu_mem_wready,
    input  logic         gpu_mem_bvalid,
    output logic         gpu_mem_bready,
    output logic         gpu_cache_inv_valid,
    output logic [63:0]  gpu_cache_inv_addr,
    input  logic         gpu_cache_inv_ready,

    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd
);

    wire sel_uart_rd  = rd_req && (rd_addr >= UART_BASE) && (rd_addr < (UART_BASE + REGION_SIZE));
    wire sel_mbox_rd  = rd_req && (rd_addr >= MBOX_BASE) && (rd_addr < (MBOX_BASE + REGION_SIZE));
    wire sel_host_rd  = rd_req && (rd_addr >= HOST_BASE) && (rd_addr < (HOST_BASE + REGION_SIZE));
    wire sel_security_rd = rd_req && (rd_addr >= SECURITY_BASE) && (rd_addr < (SECURITY_BASE + REGION_SIZE));
    wire sel_gpu_rd   = ENABLE_GPU && rd_req && (rd_addr >= GPU_BASE) && (rd_addr < (GPU_BASE + REGION_SIZE));
    wire sel_plic_rd  = rd_req && (rd_addr >= PLIC_BASE) && (rd_addr < (PLIC_BASE + PLIC_REGION_SIZE));
    wire sel_timer_rd = rd_req && (rd_addr >= TIMER_BASE) && (rd_addr < (TIMER_BASE + TIMER_REGION_SIZE));

    wire sel_uart_wr  = wr_req && (wr_addr >= UART_BASE) && (wr_addr < (UART_BASE + REGION_SIZE));
    wire sel_mbox_wr  = wr_req && (wr_addr >= MBOX_BASE) && (wr_addr < (MBOX_BASE + REGION_SIZE));
    wire sel_host_wr  = wr_req && (wr_addr >= HOST_BASE) && (wr_addr < (HOST_BASE + REGION_SIZE));
    wire sel_security_wr = wr_req && (wr_addr >= SECURITY_BASE) && (wr_addr < (SECURITY_BASE + REGION_SIZE));
    wire sel_gpu_wr   = ENABLE_GPU && wr_req && (wr_addr >= GPU_BASE) && (wr_addr < (GPU_BASE + REGION_SIZE));
    wire sel_plic_wr  = wr_req && (wr_addr >= PLIC_BASE) && (wr_addr < (PLIC_BASE + PLIC_REGION_SIZE));
    wire sel_timer_wr = wr_req && (wr_addr >= TIMER_BASE) && (wr_addr < (TIMER_BASE + TIMER_REGION_SIZE));

    logic [31:0] uart_rdata, mbox_rdata, host_rdata, security_rdata, gpu_rdata, plic_rdata, timer_rdata;
    logic        uart_ack,   mbox_ack,   host_ack,   security_ack,   gpu_ack,   plic_ack,   timer_ack;
    logic        security_cfg_arready, security_cfg_rvalid;
    logic        security_cfg_awready, security_cfg_wready, security_cfg_bvalid;
    channel_fwd_t security_noc_tx, security_noc_rx;
    channel_bwd_t security_noc_tx_bwd, security_noc_rx_bwd;

    uart_console_mmio #(
        .ENABLE_CONSOLE_OUTPUT(UART_ENABLE_CONSOLE_OUTPUT),
        .FLUSH_CONSOLE_OUTPUT(UART_FLUSH_CONSOLE_OUTPUT)
    ) u_uart (
        .clk(clk),
        .rst_n(rst_n),
        .addr(sel_uart_wr ? wr_addr : rd_addr),
        .wdata(wr_data),
        .we(sel_uart_wr),
        .req(sel_uart_rd || sel_uart_wr),
        .rdata(uart_rdata),
        .ack(uart_ack)
    );

    mailbox_noc #(
        .NODE_ADDR(NODE_ADDR),
        .RESET_TX_DEST(RESET_TX_DEST)
    ) u_mailbox (
        .clk(clk),
        .rst_n(rst_n),
        .addr(sel_mbox_wr ? wr_addr : rd_addr),
        .wdata(wr_data),
        .we(sel_mbox_wr),
        .req(sel_mbox_rd || sel_mbox_wr),
        .rdata(mbox_rdata),
        .ack(mbox_ack),
        .irq(mailbox_irq),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd)
    );

    host_status_mmio u_host_status (
        .clk(clk),
        .rst_n(rst_n),
        .addr(sel_host_wr ? wr_addr : rd_addr),
        .wdata(wr_data),
        .we(sel_host_wr),
        .req(sel_host_rd || sel_host_wr),
        .rdata(host_rdata),
        .ack(host_ack),
        .done(host_done),
        .status(host_status)
    );

    assign security_noc_rx = '0;
    assign security_noc_tx_bwd = '1;

    security_subsystem_programmable u_security (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(security_noc_tx),
        .noc_tx_bwd(security_noc_tx_bwd),
        .noc_rx(security_noc_rx),
        .noc_rx_bwd(security_noc_rx_bwd),
        .cfg_araddr(rd_addr),
        .cfg_arvalid(sel_security_rd),
        .cfg_arready(security_cfg_arready),
        .cfg_rdata(security_rdata),
        .cfg_rvalid(security_cfg_rvalid),
        .cfg_rready(1'b1),
        .cfg_awaddr(wr_addr),
        .cfg_awvalid(sel_security_wr),
        .cfg_awready(security_cfg_awready),
        .cfg_wdata(wr_data),
        .cfg_wstrb(4'hF),
        .cfg_wvalid(sel_security_wr),
        .cfg_wready(security_cfg_wready),
        .cfg_bvalid(security_cfg_bvalid),
        .cfg_bready(1'b1)
    );

    assign security_ack = sel_security_rd ? security_cfg_rvalid : security_cfg_bvalid;

    generate
        if (ENABLE_GPU) begin : gen_gpu_mmio
            gpu_mmio #(
                .NODE_ID(NODE_ADDR)
            ) u_gpu (
                .clk(clk),
                .rst_n(rst_n),
                .addr(sel_gpu_wr ? wr_addr : rd_addr),
                .wdata(wr_data),
                .we(sel_gpu_wr),
                .req(sel_gpu_rd || sel_gpu_wr),
                .rdata(gpu_rdata),
                .ack(gpu_ack),
                .mem_araddr(gpu_mem_araddr),
                .mem_arvalid(gpu_mem_arvalid),
                .mem_arready(gpu_mem_arready),
                .mem_rdata(gpu_mem_rdata),
                .mem_rvalid(gpu_mem_rvalid),
                .mem_rready(gpu_mem_rready),
                .mem_awaddr(gpu_mem_awaddr),
                .mem_awvalid(gpu_mem_awvalid),
                .mem_awready(gpu_mem_awready),
                .mem_wdata(gpu_mem_wdata),
                .mem_wstrb(gpu_mem_wstrb),
                .mem_wvalid(gpu_mem_wvalid),
                .mem_wready(gpu_mem_wready),
                .mem_bvalid(gpu_mem_bvalid),
                .mem_bready(gpu_mem_bready),
                .cache_inv_valid(gpu_cache_inv_valid),
                .cache_inv_addr(gpu_cache_inv_addr),
                .cache_inv_ready(gpu_cache_inv_ready)
            );
        end else begin : gen_no_gpu_mmio
            assign gpu_rdata = 32'h0;
            assign gpu_ack   = 1'b0;
            assign gpu_mem_araddr = 64'h0;
            assign gpu_mem_arvalid = 1'b0;
            assign gpu_mem_rready = 1'b0;
            assign gpu_mem_awaddr = 64'h0;
            assign gpu_mem_awvalid = 1'b0;
            assign gpu_mem_wdata = 128'h0;
            assign gpu_mem_wstrb = 16'h0;
            assign gpu_mem_wvalid = 1'b0;
            assign gpu_mem_bready = 1'b0;
            assign gpu_cache_inv_valid = 1'b0;
            assign gpu_cache_inv_addr = 64'h0;
        end
    endgenerate

    plic_simple #(
        .BASE_ADDR(PLIC_BASE)
    ) u_plic (
        .clk(clk),
        .rst_n(rst_n),
        .addr(sel_plic_wr ? wr_addr : rd_addr),
        .wdata(wr_data),
        .we(sel_plic_wr),
        .req(sel_plic_rd || sel_plic_wr),
        .rdata(plic_rdata),
        .ack(plic_ack),
        .source_irq(mailbox_irq),
        .irq(external_irq)
    );

    timer #(
        .MTIME_STEP(TIMER_MTIME_STEP)
    ) u_timer (
        .clk(clk),
        .rst_n(rst_n),
        .addr(sel_timer_wr ? wr_addr : rd_addr),
        .wdata(wr_data),
        .we(sel_timer_wr),
        .req(sel_timer_rd || sel_timer_wr),
        .rdata(timer_rdata),
        .ack(timer_ack),
        .timer_irq(timer_irq),
        .software_irq(software_irq)
    );

    always_comb begin
        if (sel_timer_rd)
            rd_data = timer_rdata;
        else if (sel_plic_rd)
            rd_data = plic_rdata;
        else if (sel_gpu_rd)
            rd_data = gpu_rdata;
        else if (sel_security_rd)
            rd_data = security_rdata;
        else if (sel_mbox_rd)
            rd_data = mbox_rdata;
        else if (sel_uart_rd)
            rd_data = uart_rdata;
        else if (sel_host_rd)
            rd_data = host_rdata;
        else
            rd_data = 32'h0;
    end

    always_comb begin
        if (sel_timer_rd)
            rd_ack = timer_ack;
        else if (sel_plic_rd)
            rd_ack = plic_ack;
        else if (sel_gpu_rd)
            rd_ack = gpu_ack;
        else if (sel_security_rd)
            rd_ack = security_ack;
        else if (sel_mbox_rd)
            rd_ack = mbox_ack;
        else if (sel_uart_rd)
            rd_ack = uart_ack;
        else if (sel_host_rd)
            rd_ack = host_ack;
        else
            rd_ack = rd_req;
    end

    always_comb begin
        if (sel_timer_wr)
            wr_ack = timer_ack;
        else if (sel_plic_wr)
            wr_ack = plic_ack;
        else if (sel_gpu_wr)
            wr_ack = gpu_ack;
        else if (sel_security_wr)
            wr_ack = security_ack;
        else if (sel_mbox_wr)
            wr_ack = mbox_ack;
        else if (sel_uart_wr)
            wr_ack = uart_ack;
        else if (sel_host_wr)
            wr_ack = host_ack;
        else
            wr_ack = wr_req;
    end

endmodule
