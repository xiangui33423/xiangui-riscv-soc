// ============================================================================
// RV64 Dual-Issue Superscalar CPU - Performance Cache Wrapper + Unified L2
// ----------------------------------------------------------------------------
// L1:
//   - ICache prefetch
//   - DCache WB/WA/WB buffer/MMIO bypass
// L2:
//   - unified 128-bit cache
// ============================================================================

module rv64_superscalar_6stage_cached_perf #(
    parameter logic [63:0] RESET_PC = 64'h0,
    parameter logic [63:0] HART_ID  = 64'h0,
    parameter int ICACHE_SIZE_BYTES = 4096,
    parameter int DCACHE_SIZE_BYTES = 4096,
    parameter int L2_CACHE_SIZE_BYTES = 32768,
    parameter int L2_CACHE_WAYS = 4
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

    // Unified external memory interface (behind L2)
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

    logic [63:0]  core_dmem_addr_exact;
    logic [63:0]  core_dmem_addr_for_cache;
    logic [15:0]  core_dmem_wstrb;
    logic         core_flush;
    logic         core_dmem_is_ptw;
    logic         core_dmem_aw_is_sc;
    logic         core_lsu_atomic_valid;
    logic         core_lsu_atomic_is_write;
    logic [1:0]   core_lsu_atomic_kind;

    // L1 <-> L2
    logic [63:0]  l2_ic_araddr;
    logic         l2_ic_arvalid;
    logic         l2_ic_arready;
    logic [127:0] l2_ic_rdata;
    logic         l2_ic_rvalid;
    logic         l2_ic_rready;

    logic [63:0]  l2_dc_araddr;
    logic         l2_dc_arvalid;
    logic         l2_dc_arready;
    logic [127:0] l2_dc_rdata;
    logic         l2_dc_rvalid;
    logic         l2_dc_rready;
    logic [63:0]  l2_dc_awaddr;
    logic         l2_dc_aw_is_sc;
    logic         l2_dc_awvalid;
    logic         l2_dc_awready;
    logic [127:0] l2_dc_wdata;
    logic [15:0]  l2_dc_wstrb;
    logic         l2_dc_wvalid;
    logic         l2_dc_wready;
    logic         l2_dc_bvalid;
    logic         l2_dc_bready;
    logic         dcache_inv_ready;
    logic         l2_inv_ready;

    function automatic [15:0] gen_store_wstrb(
        input [2:0]  funct3,
        input [63:0] addr
    );
        logic [15:0] mask;
        begin
            mask = 16'h0000;
            case (funct3)
                3'b000: mask = 16'h0001 << addr[3:0];
                3'b001: mask = 16'h0003 << addr[3:0];
                3'b010: mask = 16'h000f << addr[3:0];
                default: mask = 16'h00ff << addr[3:0];
            endcase
            gen_store_wstrb = mask;
        end
    endfunction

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
        .reservation_inv_valid(cache_inv_valid),
        .reservation_inv_addr(cache_inv_addr),
        .lsu_atomic_valid(core_lsu_atomic_valid),
        .lsu_atomic_is_write(core_lsu_atomic_is_write),
        .lsu_atomic_kind(core_lsu_atomic_kind),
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

    assign core_dmem_addr_exact = u_cpu.u_lsu.addr_reg;
    assign core_dmem_is_ptw     = u_cpu.ptw_busy;
    assign core_dmem_addr_for_cache = core_dmem_is_ptw ? core_dmem_araddr : core_dmem_addr_exact;
    assign core_dmem_wstrb      = gen_store_wstrb(u_cpu.u_lsu.funct3_reg, u_cpu.u_lsu.addr_reg);
    assign core_flush           = u_cpu.flush;
    // Tag every atomic RMW commit beat (SC and AMO) so lower cache levels can
    // cancel an in-flight write if a peer invalidate arrives before commit.
    assign core_dmem_aw_is_sc   = core_lsu_atomic_valid &&
                                  core_lsu_atomic_is_write;

    icache_prefetch #(
        .CACHE_SIZE(ICACHE_SIZE_BYTES)
    ) u_icache (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_addr(core_imem_araddr),
        .cpu_valid(core_imem_arvalid),
        .cpu_rdata(core_imem_rdata),
        .cpu_ready(core_imem_rvalid),
        .flush(core_flush),
        .mem_araddr(l2_ic_araddr),
        .mem_arvalid(l2_ic_arvalid),
        .mem_arready(l2_ic_arready),
        .mem_rdata(l2_ic_rdata),
        .mem_rvalid(l2_ic_rvalid),
        .mem_rready(l2_ic_rready)
    );

    assign core_imem_arready = 1'b1;

    dcache_perf #(
        .CACHE_SIZE(DCACHE_SIZE_BYTES),
        .WAYS(2),
        .LINE_SIZE(16),
        .WB_DEPTH(4)
    ) u_dcache (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_araddr(core_dmem_addr_for_cache),
        .cpu_arvalid(core_dmem_arvalid),
        .cpu_arready(core_dmem_arready),
        .cpu_rdata(core_dmem_rdata),
        .cpu_rvalid(core_dmem_rvalid),
        .cpu_rready(core_dmem_rready),
        .cpu_awaddr(core_dmem_addr_exact),
        .cpu_awvalid(core_dmem_awvalid),
        .cpu_aw_is_sc(core_dmem_aw_is_sc),
        .cpu_awready(core_dmem_awready),
        .cpu_wdata(core_dmem_wdata),
        .cpu_wstrb(core_dmem_wstrb),
        .cpu_wvalid(core_dmem_wvalid),
        .cpu_wready(core_dmem_wready),
        .cpu_bvalid(core_dmem_bvalid),
        .cpu_bready(core_dmem_bready),
        .mem_araddr(l2_dc_araddr),
        .mem_arvalid(l2_dc_arvalid),
        .mem_arready(l2_dc_arready),
        .mem_rdata(l2_dc_rdata),
        .mem_rvalid(l2_dc_rvalid),
        .mem_rready(l2_dc_rready),
        .mem_awaddr(l2_dc_awaddr),
        .mem_awvalid(l2_dc_awvalid),
        .mem_aw_is_sc(l2_dc_aw_is_sc),
        .mem_awready(l2_dc_awready),
        .mem_wdata(l2_dc_wdata),
        .mem_wstrb(l2_dc_wstrb),
        .mem_wvalid(l2_dc_wvalid),
        .mem_wready(l2_dc_wready),
        .mem_bvalid(l2_dc_bvalid),
        .mem_bready(l2_dc_bready),
        .inv_valid(cache_inv_valid),
        .inv_addr(cache_inv_addr),
        .inv_ready(dcache_inv_ready)
    );

    l2cache #(
        .CACHE_SIZE(L2_CACHE_SIZE_BYTES),
        .WAYS(L2_CACHE_WAYS),
        .LINE_SIZE(16)
    ) u_l2cache (
        .clk(clk),
        .rst_n(rst_n),
        .ic_araddr(l2_ic_araddr),
        .ic_arvalid(l2_ic_arvalid),
        .ic_arready(l2_ic_arready),
        .ic_rdata(l2_ic_rdata),
        .ic_rvalid(l2_ic_rvalid),
        .ic_rready(l2_ic_rready),
        .dc_araddr(l2_dc_araddr),
        .dc_arvalid(l2_dc_arvalid),
        .dc_arready(l2_dc_arready),
        .dc_rdata(l2_dc_rdata),
        .dc_rvalid(l2_dc_rvalid),
        .dc_rready(l2_dc_rready),
        .dc_awaddr(l2_dc_awaddr),
        .dc_awvalid(l2_dc_awvalid),
        .dc_aw_is_sc(l2_dc_aw_is_sc),
        .dc_awready(l2_dc_awready),
        .dc_wdata(l2_dc_wdata),
        .dc_wstrb(l2_dc_wstrb),
        .dc_wvalid(l2_dc_wvalid),
        .dc_wready(l2_dc_wready),
        .dc_bvalid(l2_dc_bvalid),
        .dc_bready(l2_dc_bready),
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
        .mem_bready(mem_bready),
        .inv_valid(cache_inv_valid),
        .inv_addr(cache_inv_addr),
        .inv_ready(l2_inv_ready)
    );

    assign cache_inv_ready = dcache_inv_ready && l2_inv_ready;

endmodule
