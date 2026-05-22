// ============================================================================
// Gshare Branch Predictor
// ============================================================================
// 2-bit saturating counter with global history XOR

module gshare_predictor #(
    parameter GHR_WIDTH = 8,
    parameter PHT_SIZE = 256
) (
    input  logic        clk,
    input  logic        rst_n,

    // Prediction interface
    input  logic [63:0] pc,
    input  logic        predict_en,
    output logic        predict_taken,

    // Update interface
    input  logic [63:0] update_pc,
    input  logic        update_en,
    input  logic        actual_taken
);

    localparam PHT_BITS = $clog2(PHT_SIZE);

    // Global history register
    logic [GHR_WIDTH-1:0] ghr;

    // Pattern history table (2-bit saturating counters)
    logic [1:0] pht [PHT_SIZE];

    // Prediction logic
    logic [PHT_BITS-1:0] pred_index;
    assign pred_index = pc[PHT_BITS+1:2] ^ ghr[PHT_BITS-1:0];
    assign predict_taken = predict_en && (pht[pred_index][1] == 1'b1);

    // Update logic
    logic [PHT_BITS-1:0] update_index;
    assign update_index = update_pc[PHT_BITS+1:2] ^ ghr[PHT_BITS-1:0];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ghr <= '0;
            for (int i = 0; i < PHT_SIZE; i++) begin
                pht[i] <= 2'b01; // Weakly not taken
            end
        end else begin
            if (update_en) begin
                // Update GHR
                ghr <= {ghr[GHR_WIDTH-2:0], actual_taken};

                // Update PHT (2-bit saturating counter)
                if (actual_taken) begin
                    if (pht[update_index] != 2'b11)
                        pht[update_index] <= pht[update_index] + 1'b1;
                end else begin
                    if (pht[update_index] != 2'b00)
                        pht[update_index] <= pht[update_index] - 1'b1;
                end
            end
        end
    end

endmodule
