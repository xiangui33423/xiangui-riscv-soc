// ============================================================================
// RV64 Dual-Issue Superscalar CPU - 6-Stage Pipeline with Simple L1 Caches
// ----------------------------------------------------------------------------
// This top level keeps the proven rv64_superscalar_6stage core unchanged and
// inserts lightweight I-cache / D-cache wrappers in front of external memory.
// ============================================================================

module rv64_superscalar_6stage_cached #(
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

    // External memory interface (behind caches)
    output logic [63:0]  imem_araddr,
    output logic         imem_arvalid,
    input  logic         imem_arready,
    input  logic [127:0] imem_rdata,
    input  logic         imem_rvalid,
    output logic         imem_rready,

    output logic [63:0]  dmem_araddr,
    output logic         dmem_arvalid,
    input  logic         dmem_arready,
    input  logic [127:0] dmem_rdata,
    input  logic         dmem_rvalid,
    output logic         dmem_rready,

    output logic [63:0]  dmem_awaddr,
    output logic         dmem_awvalid,
    input  logic         dmem_awready,
    output logic [127:0] dmem_wdata,
    output logic         dmem_wvalid,
    input  logic         dmem_wready,
    input  logic         dmem_bvalid,
    output logic         dmem_bready
);

    // ------------------------------------------------------------------------
    // Core-side memory signals
    // ------------------------------------------------------------------------
    logic [63:0]  core_imem_araddr;
    logic         core_imem_arvalid;
    logic         core_imem_arready;
    logic [127:0] core_imem_rdata;
    logic         core_imem_rvalid;
    logic         core_imem_rready;

    logic [63:0]  core_dmem_araddr;
    logic         core_dmem_arvalid;
    logic         core_dmem_arready;
    logic [127:0] core_dmem_rdata;
    logic         core_dmem_rvalid;
    logic         core_dmem_rready;

    logic [63:0]  core_dmem_awaddr;
    logic         core_dmem_awvalid;
    logic         core_dmem_awready;
    logic [127:0] core_dmem_wdata;
    logic         core_dmem_wvalid;
    logic         core_dmem_wready;
    logic         core_dmem_bvalid;
    logic         core_dmem_bready;
    logic         core_lsu_atomic_valid_unused;
    logic         core_lsu_atomic_is_write_unused;
    logic [1:0]   core_lsu_atomic_kind_unused;

    // ------------------------------------------------------------------------
    // Proven CPU core
    // ------------------------------------------------------------------------
    rv64_superscalar_6stage #(
        .RESET_PC(RESET_PC),
        .HART_ID(HART_ID)
    ) u_cpu (
        .clk(clk),
        .rst_n(rst_n),
`ifdef RV64_ENABLE_EXTERNAL_IRQ
        .external_irq(external_irq),
        .timer_irq(timer_irq),
        .software_irq(software_irq),
`endif
        .reservation_inv_valid(1'b0),
        .reservation_inv_addr(64'h0),
        .lsu_atomic_valid(core_lsu_atomic_valid_unused),
        .lsu_atomic_is_write(core_lsu_atomic_is_write_unused),
        .lsu_atomic_kind(core_lsu_atomic_kind_unused),
        .imem_araddr(core_imem_araddr),
        .imem_arvalid(core_imem_arvalid),
        .imem_arready(core_imem_arready),
        .imem_rdata(core_imem_rdata),
        .imem_rvalid(core_imem_rvalid),
        .imem_rready(core_imem_rready),
        .dmem_araddr(core_dmem_araddr),
        .dmem_arvalid(core_dmem_arvalid),
        .dmem_arready(core_dmem_arready),
        .dmem_rdata(core_dmem_rdata),
        .dmem_rvalid(core_dmem_rvalid),
        .dmem_rready(core_dmem_rready),
        .dmem_awaddr(core_dmem_awaddr),
        .dmem_awvalid(core_dmem_awvalid),
        .dmem_awready(core_dmem_awready),
        .dmem_wdata(core_dmem_wdata),
        .dmem_wvalid(core_dmem_wvalid),
        .dmem_wready(core_dmem_wready),
        .dmem_bvalid(core_dmem_bvalid),
        .dmem_bready(core_dmem_bready)
    );

    // ------------------------------------------------------------------------
    // I-cache
    // ------------------------------------------------------------------------
    icache_simple #(
        .CACHE_SIZE(4096)
    ) u_icache (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_addr(core_imem_araddr),
        .cpu_valid(core_imem_arvalid),
        .cpu_rdata(core_imem_rdata),
        .cpu_ready(core_imem_rvalid),
        .mem_araddr(imem_araddr),
        .mem_arvalid(imem_arvalid),
        .mem_arready(imem_arready),
        .mem_rdata(imem_rdata),
        .mem_rvalid(imem_rvalid),
        .mem_rready(imem_rready)
    );

    assign core_imem_arready = 1'b1;

    // ------------------------------------------------------------------------
    // D-cache
    // ------------------------------------------------------------------------
    dcache_simple #(
        .CACHE_SIZE(4096)
    ) u_dcache (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_araddr(core_dmem_araddr),
        .cpu_arvalid(core_dmem_arvalid),
        .cpu_arready(core_dmem_arready),
        .cpu_rdata(core_dmem_rdata),
        .cpu_rvalid(core_dmem_rvalid),
        .cpu_rready(core_dmem_rready),
        .cpu_awaddr(core_dmem_awaddr),
        .cpu_awvalid(core_dmem_awvalid),
        .cpu_awready(core_dmem_awready),
        .cpu_wdata(core_dmem_wdata),
        .cpu_wvalid(core_dmem_wvalid),
        .cpu_wready(core_dmem_wready),
        .cpu_bvalid(core_dmem_bvalid),
        .cpu_bready(core_dmem_bready),
        .mem_araddr(dmem_araddr),
        .mem_arvalid(dmem_arvalid),
        .mem_arready(dmem_arready),
        .mem_rdata(dmem_rdata),
        .mem_rvalid(dmem_rvalid),
        .mem_rready(dmem_rready),
        .mem_awaddr(dmem_awaddr),
        .mem_awvalid(dmem_awvalid),
        .mem_awready(dmem_awready),
        .mem_wdata(dmem_wdata),
        .mem_wvalid(dmem_wvalid),
        .mem_wready(dmem_wready),
        .mem_bvalid(dmem_bvalid),
        .mem_bready(dmem_bready)
    );

endmodule
