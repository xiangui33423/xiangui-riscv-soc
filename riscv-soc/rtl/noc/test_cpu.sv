// Simple test CPU for NoC validation
module test_cpu #(
    parameter int NODE_ID = 0
)(
    input  logic clk,
    input  logic rst_n,

    // NoC interface
    output logic        req_valid,
    input  logic        req_ready,
    output logic [63:0] req_addr,
    output logic [63:0] req_data,
    output logic        req_we,

    input  logic        resp_valid,
    output logic        resp_ready,
    input  logic [63:0] resp_data
);

    typedef enum logic [1:0] {
        IDLE,
        SEND_REQ,
        WAIT_RESP
    } state_t;

    state_t state;
    logic [7:0] test_count;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            req_valid <= 1'b0;
            resp_ready <= 1'b1;
            test_count <= 0;
        end else begin
            case (state)
                IDLE: begin
                    if (test_count < 4) begin
                        state <= SEND_REQ;
                    end
                end

                SEND_REQ: begin
                    req_valid <= 1'b1;
                    req_addr <= {56'b0, 8'((NODE_ID + test_count + 1) & 8'hF)};
                    req_data <= {32'h0, NODE_ID[7:0], test_count, 16'hABCD};
                    req_we <= 1'b1;

                    if (req_ready) begin
                        req_valid <= 1'b0;
                        state <= WAIT_RESP;
                    end
                end

                WAIT_RESP: begin
                    if (resp_valid) begin
                        test_count <= test_count + 1;
                        state <= IDLE;
                    end
                end
            endcase
        end
    end

endmodule
