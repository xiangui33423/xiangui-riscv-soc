// ============================================================================
// MMU RV64 - SV39 Memory Management Unit
// ----------------------------------------------------------------------------
// Standalone helper around tlb_rv64 + ptw_rv64. Not currently used by the
// superscalar core top, but kept buildable for focused MMU experiments.
// ============================================================================

module mmu_rv64 (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [63:0] vaddr,
    input  logic        req,
    input  logic [63:0] satp,
    output logic [63:0] paddr,
    output logic        ack,
    output logic        fault,

    output logic [63:0] ptw_mem_addr,
    output logic        ptw_mem_req,
    input  logic [127:0] ptw_mem_rdata,
    input  logic        ptw_mem_ack
);

    logic        tlb_hit, tlb_update;
    logic [63:0] tlb_paddr;
    logic [7:0]  tlb_flags;
    logic [1:0]  tlb_level;
    logic        ptw_busy, ptw_done, ptw_fault;
    logic [43:0] ptw_ppn;
    logic [7:0]  ptw_flags;
    logic [1:0]  ptw_level;

    logic vm_enable;
    assign vm_enable = (satp[63:60] == 4'h8);

    tlb_rv64 u_tlb (
        .clk(clk),
        .rst_n(rst_n),
        .vaddr(vaddr),
        .lookup_en(req && vm_enable),
        .hit(tlb_hit),
        .paddr(tlb_paddr),
        .pte_flags(tlb_flags),
        .page_level(tlb_level),
        .update_en(tlb_update),
        .vpn_in(vaddr[38:12]),
        .ppn_in(ptw_ppn),
        .flags_in(ptw_flags),
        .level_in(ptw_level),
        .flush(1'b0)
    );

    ptw_rv64 u_ptw (
        .clk(clk),
        .rst_n(rst_n),
        .vaddr(vaddr),
        .satp(satp),
        .access_type(2'd1),
        .start(req && vm_enable && !tlb_hit && !ptw_busy),
        .busy(ptw_busy),
        .done(ptw_done),
        .fault(ptw_fault),
        .ppn_out(ptw_ppn),
        .flags_out(ptw_flags),
        .level_out(ptw_level),
        .mem_araddr(ptw_mem_addr),
        .mem_arvalid(ptw_mem_req),
        .mem_arready(1'b1),
        .mem_rdata(ptw_mem_rdata),
        .mem_rvalid(ptw_mem_ack),
        .mem_rready()
    );

    assign tlb_update = ptw_done && !ptw_fault;
    assign paddr = !vm_enable ? vaddr : (tlb_hit ? tlb_paddr : vaddr);
    assign ack   = req && (!vm_enable || tlb_hit || ptw_done);
    assign fault = req && vm_enable && ptw_done && ptw_fault;

endmodule
