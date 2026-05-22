// ============================================================================
// MMU - Memory Management Unit (SV32)
// ============================================================================

module mmu (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] vaddr,
    input  logic        req,
    input  logic [31:0] satp,
    output logic [31:0] paddr,
    output logic        ack,
    output logic        fault,

    output logic [31:0] ptw_mem_addr,
    output logic        ptw_mem_req,
    input  logic [31:0] ptw_mem_rdata,
    input  logic        ptw_mem_ack
);

    logic tlb_hit, tlb_update;
    logic [31:0] tlb_paddr;
    logic [7:0] tlb_flags;
    logic ptw_start, ptw_done, ptw_fault;
    logic [21:0] ptw_ppn;
    logic [7:0] ptw_flags;

    tlb u_tlb (
        .clk(clk), .rst_n(rst_n),
        .vaddr(vaddr), .lookup_en(req),
        .hit(tlb_hit), .paddr(tlb_paddr), .pte_flags(tlb_flags),
        .update_en(tlb_update), .vpn_in(vaddr[31:12]),
        .ppn_in(ptw_ppn), .flags_in(ptw_flags),
        .flush(1'b0)
    );

    ptw u_ptw (
        .clk(clk), .rst_n(rst_n),
        .vaddr(vaddr), .satp(satp),
        .start(ptw_start), .done(ptw_done), .fault(ptw_fault),
        .ppn_out(ptw_ppn), .flags_out(ptw_flags),
        .mem_addr(ptw_mem_addr), .mem_req(ptw_mem_req),
        .mem_rdata(ptw_mem_rdata), .mem_ack(ptw_mem_ack)
    );

    typedef enum logic [1:0] {IDLE, TLB_LOOKUP, PTW_WALK, UPDATE} state_e;
    state_e state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else case (state)
            IDLE: if (req) state <= TLB_LOOKUP;
            TLB_LOOKUP: state <= tlb_hit ? IDLE : PTW_WALK;
            PTW_WALK: if (ptw_done) state <= UPDATE;
            UPDATE: state <= IDLE;
        endcase
    end

    assign ptw_start = (state == TLB_LOOKUP) && !tlb_hit;
    assign tlb_update = (state == UPDATE);
    assign paddr = tlb_hit ? tlb_paddr : {10'h0, ptw_ppn[9:0], vaddr[11:0]};
    assign ack = (state == TLB_LOOKUP && tlb_hit) || (state == UPDATE);
    assign fault = ptw_fault;

endmodule
