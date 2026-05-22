// ============================================================================
// UART - Simplified for Linux console
// ============================================================================

module uart (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack,
    output logic        tx,
    input  logic        rx
);

    logic [7:0] tx_data, rx_data;
    logic tx_valid, rx_valid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_data <= 8'h0;
            tx_valid <= 1'b0;
        end else if (req && we && addr[3:0] == 4'h0) begin
            tx_data <= wdata[7:0];
            tx_valid <= 1'b1;
        end else begin
            tx_valid <= 1'b0;
        end
    end

    assign rdata = {24'h0, rx_data};
    assign ack = req;
    assign tx = 1'b1;

endmodule
