// ============================================================================
// PTW - Page Table Walker (SV32)
// ============================================================================

module ptw (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] vaddr,
    input  logic [31:0] satp,
    input  logic        start,
    output logic        done,
    output logic        fault,
    output logic [21:0] ppn_out,
    output logic [7:0]  flags_out,

    output logic [31:0] mem_addr,
    output logic        mem_req,
    input  logic [31:0] mem_rdata,
    input  logic        mem_ack
);

    typedef enum logic [1:0] {IDLE, L1_READ, L2_READ, DONE} state_e;
    state_e state_curr, state_next;

    logic [31:0] pte_l1, pte_l2;
    logic [21:0] ppn_base;

    assign ppn_base = satp[21:0];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_curr <= IDLE;
            pte_l1 <= 32'h0;
            pte_l2 <= 32'h0;
        end else begin
            state_curr <= state_next;
            if (state_curr == L1_READ && mem_ack) pte_l1 <= mem_rdata;
            if (state_curr == L2_READ && mem_ack) pte_l2 <= mem_rdata;
        end
    end

    always_comb begin
        state_next = state_curr;
        case (state_curr)
            IDLE: if (start) state_next = L1_READ;
            L1_READ: if (mem_ack) state_next = L2_READ;
            L2_READ: if (mem_ack) state_next = DONE;
            DONE: state_next = IDLE;
        endcase
    end

    assign mem_req = (state_curr == L1_READ) || (state_curr == L2_READ);
    /* verilator lint_off WIDTHEXPAND */
    /* verilator lint_off WIDTHTRUNC */
    assign mem_addr = (state_curr == L1_READ) ? {ppn_base[9:0], vaddr[31:22], 2'b00} :
                      {pte_l1[31:10], vaddr[21:12], 2'b00};
    /* verilator lint_on WIDTHTRUNC */
    /* verilator lint_on WIDTHEXPAND */
    assign done = (state_curr == DONE);
    assign fault = done && !pte_l2[0];
    assign ppn_out = pte_l2[31:10];
    assign flags_out = pte_l2[7:0];

endmodule
