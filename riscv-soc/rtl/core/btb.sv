// ============================================================================
// Branch Target Buffer (BTB) Module
// ============================================================================
// Description: Provides branch prediction using a 2-bit saturating counter
//              and target caching for conditional branches.
//
// Two read ports:
//   Port A (fetch_pc):   Used by IF stage to redirect the fetch PC
//   Port B (curr_pc):    Used to read prediction for the instruction entering ID
//                        (passed through IF/ID pipeline reg to be verified in EX)
//
// Parameters:
//   BTB_ENTRIES  : Number of BTB entries (default 16)
//   BTB_ADDR_BITS: Index width in bits   (default 4, log2(16))
//
// Prediction state encoding:
//   2'b11: Strongly Taken
//   2'b10: Weakly Taken
//   2'b01: Weakly Not Taken
//   2'b00: Strongly Not Taken
// ============================================================================

module btb #(
    parameter int BTB_ENTRIES   = 16
) (
    input  logic clk,
    input  logic rst_n,

    // ========================================================================
    // Read port A: Fetch-PC based prediction (drives PC redirect)
    // ========================================================================
    input  logic [31:0] fetch_pc,
    output logic        fetch_pred_taken,    // Prediction: branch taken
    output logic [31:0] fetch_pred_target,   // Predicted branch target
    output logic        fetch_pred_valid,    // BTB hit for fetch_pc

    // ========================================================================
    // Read port B: Current-PC based prediction (passed to IF/ID pipeline reg)
    // ========================================================================
    input  logic [31:0] curr_pc,
    output logic        curr_pred_taken,     // Prediction for instruction at curr_pc
    output logic [31:0] curr_pred_target,    // Predicted target for curr_pc
    output logic        curr_pred_valid,     // BTB hit for curr_pc

    // ========================================================================
    // EX Stage: Update BTB after branch resolution
    // ========================================================================
    input  logic [31:0] ex_pc,            // PC of the resolved branch
    input  logic        ex_is_branch,     // Is this a branch instruction?
    input  logic        ex_actual_taken,  // Actual branch result
    input  logic [31:0] ex_actual_target, // Actual branch target
    input  logic        ex_valid          // EX result is valid
);

    // ========================================================================
    // Local parameters
    // ========================================================================
    localparam int BTB_ADDR_BITS = $clog2(BTB_ENTRIES);
    localparam int TAG_BITS = 32 - BTB_ADDR_BITS;

    // ========================================================================
    // BTB Storage
    // btb_valid, btb_pred: FF arrays (need async reset, small size)
    // btb_tag, btb_target: distributed RAM x2 (one copy per read port)
    // ========================================================================
    logic                btb_valid [BTB_ENTRIES-1:0];
    logic [1:0]          btb_pred  [BTB_ENTRIES-1:0];

    (* ram_style = "distributed" *) logic [TAG_BITS-1:0] btb_tag_a    [BTB_ENTRIES-1:0];
    (* ram_style = "distributed" *) logic [TAG_BITS-1:0] btb_tag_b    [BTB_ENTRIES-1:0];
    (* ram_style = "distributed" *) logic [31:0]         btb_target_a [BTB_ENTRIES-1:0];
    (* ram_style = "distributed" *) logic [31:0]         btb_target_b [BTB_ENTRIES-1:0];

    // ========================================================================
    // Read port A (fetch_pc): combinational async read
    // ========================================================================
    wire [BTB_ADDR_BITS-1:0] fa_idx = fetch_pc[BTB_ADDR_BITS-1:0];
    wire [TAG_BITS-1:0]      fa_tag = fetch_pc[31:BTB_ADDR_BITS];

    wire fa_hit = btb_valid[fa_idx] && (btb_tag_a[fa_idx] == fa_tag);

    assign fetch_pred_valid  = fa_hit;
    assign fetch_pred_taken  = fa_hit && btb_pred[fa_idx][1];
    assign fetch_pred_target = btb_target_a[fa_idx];

    // ========================================================================
    // Read port B (curr_pc): combinational async read
    // ========================================================================
    wire [BTB_ADDR_BITS-1:0] fb_idx = curr_pc[BTB_ADDR_BITS-1:0];
    wire [TAG_BITS-1:0]      fb_tag = curr_pc[31:BTB_ADDR_BITS];

    wire fb_hit = btb_valid[fb_idx] && (btb_tag_b[fb_idx] == fb_tag);

    assign curr_pred_valid  = fb_hit;
    assign curr_pred_taken  = fb_hit && btb_pred[fb_idx][1];
    assign curr_pred_target = btb_target_b[fb_idx];

    // ========================================================================
    // Write: valid + pred (async reset)
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < BTB_ENTRIES; i++) begin
                btb_valid[i] <= 1'b0;
                btb_pred[i]  <= 2'b00;
            end
        end else if (ex_is_branch && ex_valid) begin
            logic [BTB_ADDR_BITS-1:0] wr_idx;
            wr_idx = ex_pc[BTB_ADDR_BITS-1:0];

            btb_valid[wr_idx] <= 1'b1;

            case (btb_pred[wr_idx])
                2'b11: if (!ex_actual_taken) btb_pred[wr_idx] <= 2'b10;
                2'b10: if (!ex_actual_taken) btb_pred[wr_idx] <= 2'b01;
                2'b01: if ( ex_actual_taken) btb_pred[wr_idx] <= 2'b10;
                2'b00: if ( ex_actual_taken) btb_pred[wr_idx] <= 2'b01;
            endcase
        end
    end

    // ========================================================================
    // Write: tag RAM (no reset; valid bit guards stale data)
    // ========================================================================
    always_ff @(posedge clk) begin
        if (ex_is_branch && ex_valid) begin
            logic [BTB_ADDR_BITS-1:0] wr_idx;
            logic [TAG_BITS-1:0]      wr_tag;
            wr_idx = ex_pc[BTB_ADDR_BITS-1:0];
            wr_tag = ex_pc[31:BTB_ADDR_BITS];
            btb_tag_a[wr_idx] <= wr_tag;
            btb_tag_b[wr_idx] <= wr_tag;
        end
    end

    // ========================================================================
    // Write: target RAM (no reset; only written when taken)
    // ========================================================================
    always_ff @(posedge clk) begin
        if (ex_is_branch && ex_valid && ex_actual_taken) begin
            logic [BTB_ADDR_BITS-1:0] wr_idx;
            wr_idx = ex_pc[BTB_ADDR_BITS-1:0];
            btb_target_a[wr_idx] <= ex_actual_target;
            btb_target_b[wr_idx] <= ex_actual_target;
        end
    end

endmodule
