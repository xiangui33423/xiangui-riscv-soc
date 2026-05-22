// Simple BTB for cached CPU
module btb_simple #(
    parameter ENTRIES = 256
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [63:0] pc,
    output logic [63:0] target,
    output logic        hit,
    input  logic [63:0] update_pc,
    input  logic [63:0] update_target,
    input  logic        update_en
);
    localparam INDEX_BITS = $clog2(ENTRIES);
    localparam TAG_BITS = 64 - INDEX_BITS - 2;

    logic valid [ENTRIES];
    logic [TAG_BITS-1:0] tags [ENTRIES];
    logic [63:0] targets [ENTRIES];

    logic [INDEX_BITS-1:0] idx, upd_idx;
    logic [TAG_BITS-1:0] tag, upd_tag;

    assign idx = pc[INDEX_BITS+1:2];
    assign tag = pc[63:INDEX_BITS+2];
    assign upd_idx = update_pc[INDEX_BITS+1:2];
    assign upd_tag = update_pc[63:INDEX_BITS+2];

    assign hit = valid[idx] && (tags[idx] == tag);
    assign target = targets[idx];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < ENTRIES; i++) valid[i] <= 1'b0;
        end else if (update_en) begin
            valid[upd_idx] <= 1'b1;
            tags[upd_idx] <= upd_tag;
            targets[upd_idx] <= update_target;
        end
    end
endmodule
