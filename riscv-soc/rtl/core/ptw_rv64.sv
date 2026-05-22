// ============================================================================
// PTW RV64 - SV39 Page Table Walker (3-level)
// ----------------------------------------------------------------------------
// Single outstanding walk, 128-bit line read interface, supports 4 KiB / 2 MiB
// / 1 GiB leaf mappings.
// ============================================================================

module ptw_rv64 (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [63:0] vaddr,
    input  logic [63:0] satp,
    input  logic [1:0]  access_type, // 0=fetch, 1=load, 2=store
    input  logic        start,
    output logic        busy,
    output logic        done,
    output logic        fault,
    output logic [43:0] ppn_out,
    output logic [7:0]  flags_out,
    output logic [1:0]  level_out,

    output logic [63:0] mem_araddr,
    output logic        mem_arvalid,
    input  logic        mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic        mem_rvalid,
    output logic        mem_rready
);

    localparam logic [1:0] ACCESS_FETCH = 2'd0;
    localparam logic [1:0] ACCESS_LOAD  = 2'd1;
    localparam logic [1:0] ACCESS_STORE = 2'd2;

    typedef enum logic [2:0] {
        IDLE,
        ISSUE,
        WAIT_RESP,
        DESCEND,
        COMPLETE_OK,
        COMPLETE_FAULT
    } state_e;

    state_e state;

    logic [63:0] vaddr_q;
    logic [63:0] satp_q;
    logic [1:0]  access_q;
    logic [43:0] table_ppn_q;
    logic [1:0]  level_q;
    logic [63:0] pte_q;
    logic [63:0] pte_addr_q;

    logic [8:0] vpn2, vpn1, vpn0;
    logic [8:0] walk_index;
    logic [63:0] pte_addr;
    logic [63:0] pte_word;
    logic [63:0] pte_eval;
    logic        pte_v, pte_r, pte_w, pte_x;
    logic        pte_valid;
    logic        pte_leaf;
    logic        perm_ok;
    logic        superpage_align_ok;
    logic        pte_fault;

    assign vpn2 = vaddr_q[38:30];
    assign vpn1 = vaddr_q[29:21];
    assign vpn0 = vaddr_q[20:12];

    always_comb begin
        case (level_q)
            2'd2: walk_index = vpn2;
            2'd1: walk_index = vpn1;
            default: walk_index = vpn0;
        endcase
    end

    assign pte_addr = {8'h00, table_ppn_q, 12'h000} + ({52'h0, walk_index, 3'b000});
    assign pte_word = pte_addr_q[3] ? mem_rdata[127:64] : mem_rdata[63:0];
    assign pte_eval = (state == WAIT_RESP) ? pte_word : pte_q;

    assign pte_v = pte_eval[0];
    assign pte_r = pte_eval[1];
    assign pte_w = pte_eval[2];
    assign pte_x = pte_eval[3];
    assign pte_valid = pte_v && !(pte_w && !pte_r);
    assign pte_leaf = pte_r || pte_x;

    assign perm_ok =
        (access_q == ACCESS_FETCH) ? pte_x :
        (access_q == ACCESS_STORE) ? pte_w :
                                     pte_r;

    assign superpage_align_ok =
        (level_q == 2'd2) ? (pte_eval[27:10] == 18'h0) :
        (level_q == 2'd1) ? (pte_eval[18:10] == 9'h0)  :
                            1'b1;

    assign pte_fault = !pte_valid || (pte_leaf && (!perm_ok || !superpage_align_ok)) ||
                       (!pte_leaf && (level_q == 2'd0));

    assign busy = (state != IDLE);
    assign done = (state == COMPLETE_OK) || (state == COMPLETE_FAULT);
    assign fault = (state == COMPLETE_FAULT);
    assign ppn_out = pte_q[53:10];
    assign flags_out = pte_q[7:0];
    assign level_out = level_q;

    assign mem_araddr = {pte_addr[63:4], 4'b0000};
    assign mem_arvalid = (state == ISSUE) || (state == WAIT_RESP);
    assign mem_rready = 1'b1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            vaddr_q <= 64'h0;
            satp_q <= 64'h0;
            access_q <= ACCESS_FETCH;
            table_ppn_q <= 44'h0;
            level_q <= 2'd0;
            pte_q <= 64'h0;
            pte_addr_q <= 64'h0;
        end else begin
            case (state)
                IDLE: begin
                    if (start) begin
                        vaddr_q <= vaddr;
                        satp_q <= satp;
                        access_q <= access_type;
                        table_ppn_q <= satp[43:0];
                        level_q <= 2'd2;
                        pte_q <= 64'h0;
                        pte_addr_q <= 64'h0;
                        state <= ISSUE;
                    end
                end

                ISSUE: begin
                    pte_addr_q <= pte_addr;
                    if (mem_arready || !mem_arvalid)
                        state <= WAIT_RESP;
                end

                WAIT_RESP: begin
                    if (mem_rvalid) begin
                        pte_q <= pte_word;
                        if (pte_fault) begin
                            state <= COMPLETE_FAULT;
                        end else if (pte_leaf) begin
                            state <= COMPLETE_OK;
                        end else begin
                            table_ppn_q <= pte_word[53:10];
                            level_q <= level_q - 1'b1;
                            state <= DESCEND;
                        end
                    end
                end

                DESCEND: begin
                    state <= ISSUE;
                end

                COMPLETE_OK,
                COMPLETE_FAULT: begin
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
