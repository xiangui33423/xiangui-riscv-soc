// ============================================================================
// Gshare Branch Direction Predictor
// ============================================================================
// Index = PC[GHT_ADDR_BITS+1:2] XOR zero-extended GHR
// GHR updated at branch resolution (EX stage), not speculatively.
// ============================================================================

module gshare #(
    parameter int GHR_WIDTH     = 8,
    parameter int GHT_ENTRIES   = 1024
) (
    input  logic clk,
    input  logic rst_n,

    // Read port A: fetch PC direction prediction
    input  logic [31:0] fetch_pc,
    output logic        fetch_pred_taken,

    // Read port B: current PC direction prediction
    input  logic [31:0] curr_pc,
    output logic        curr_pred_taken,

    // EX stage update
    input  logic [31:0] ex_pc,
    input  logic        ex_is_branch,
    input  logic        ex_actual_taken,
    input  logic        ex_valid
);
    localparam int GHT_ADDR_BITS = $clog2(GHT_ENTRIES);

    logic [GHR_WIDTH-1:0] ghr;
    logic [1:0]           ght [GHT_ENTRIES-1:0];

    // Gshare hash: XOR PC bits with GHR (auto truncate/zero-extend)
    function automatic logic [GHT_ADDR_BITS-1:0] gs_hash(input logic [31:0] pc);
        logic [GHT_ADDR_BITS-1:0] h;
        h = pc[GHT_ADDR_BITS+1:2] ^ GHT_ADDR_BITS'(ghr);
        return h;
    endfunction

    wire [GHT_ADDR_BITS-1:0] fa_idx = gs_hash(fetch_pc);
    wire [GHT_ADDR_BITS-1:0] fb_idx = gs_hash(curr_pc);

    assign fetch_pred_taken = ght[fa_idx][1];
    assign curr_pred_taken  = ght[fb_idx][1];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ghr <= '0;
            for (int i = 0; i < GHT_ENTRIES; i++)
                ght[i] <= 2'b01;  // Weakly Not Taken
        end else if (ex_is_branch && ex_valid) begin
            automatic logic [GHT_ADDR_BITS-1:0] wr_idx;
            wr_idx = gs_hash(ex_pc);

            // 2-bit saturating counter
            if (ex_actual_taken) begin
                if (ght[wr_idx] != 2'b11)
                    ght[wr_idx] <= ght[wr_idx] + 1;
            end else begin
                if (ght[wr_idx] != 2'b00)
                    ght[wr_idx] <= ght[wr_idx] - 1;
            end

            // Shift in actual outcome
            ghr <= {ghr[GHR_WIDTH-2:0], ex_actual_taken};
        end
    end

endmodule
