// ============================================================================
// Basic BTB — target cache only, no direction prediction
// ============================================================================

module basic_btb #(
    parameter int BTB_ENTRIES   = 16
) (
    input  logic clk,
    input  logic rst_n,

    // Read port A: fetch PC
    input  logic [31:0] fetch_pc,
    output logic [31:0] fetch_pred_target,
    output logic        fetch_pred_valid,

    // Read port B: current PC
    input  logic [31:0] curr_pc,
    output logic [31:0] curr_pred_target,
    output logic        curr_pred_valid,

    // EX stage update
    input  logic [31:0] ex_pc,
    input  logic        ex_is_branch,
    input  logic        ex_actual_taken,
    input  logic [31:0] ex_actual_target,
    input  logic        ex_valid
);
    localparam int BTB_ADDR_BITS = $clog2(BTB_ENTRIES);
    localparam int TAG_BITS = 32 - BTB_ADDR_BITS;

    logic                btb_valid  [BTB_ENTRIES-1:0];
    logic [TAG_BITS-1:0] btb_tag    [BTB_ENTRIES-1:0];
    logic [31:0]         btb_target [BTB_ENTRIES-1:0];

    // Read port A
    wire [BTB_ADDR_BITS-1:0] fa_idx = fetch_pc[BTB_ADDR_BITS-1:0];
    wire [TAG_BITS-1:0]      fa_tag = fetch_pc[31:BTB_ADDR_BITS];
    wire fa_hit = btb_valid[fa_idx] && (btb_tag[fa_idx] == fa_tag);

    assign fetch_pred_valid  = fa_hit;
    assign fetch_pred_target = btb_target[fa_idx];

    // Read port B
    wire [BTB_ADDR_BITS-1:0] fb_idx = curr_pc[BTB_ADDR_BITS-1:0];
    wire [TAG_BITS-1:0]      fb_tag = curr_pc[31:BTB_ADDR_BITS];
    wire fb_hit = btb_valid[fb_idx] && (btb_tag[fb_idx] == fb_tag);

    assign curr_pred_valid  = fb_hit;
    assign curr_pred_target = btb_target[fb_idx];

    // Write port
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < BTB_ENTRIES; i++) begin
                btb_valid[i]  <= 1'b0;
                btb_tag[i]    <= '0;
                btb_target[i] <= '0;
            end
        end else if (ex_is_branch && ex_valid) begin
            automatic logic [BTB_ADDR_BITS-1:0] wr_idx;
            automatic logic [TAG_BITS-1:0]      wr_tag;
            wr_idx = ex_pc[BTB_ADDR_BITS-1:0];
            wr_tag = ex_pc[31:BTB_ADDR_BITS];

            btb_valid[wr_idx] <= 1'b1;
            btb_tag[wr_idx]   <= wr_tag;
            if (ex_actual_taken)
                btb_target[wr_idx] <= ex_actual_target;
        end
    end

endmodule
