// Simple priority arbiter
module rr_arbiter #(
    parameter int NUM_PORTS = 5
)(
    input  logic clk,
    input  logic rst_n,
    input  logic [NUM_PORTS-1:0] req,
    output logic [NUM_PORTS-1:0] grant
);

    integer i;

    always_comb begin
        grant = 0;
        for (i = 0; i < NUM_PORTS; i = i + 1) begin
            if (req[i]) begin
                grant[i] = 1'b1;
                break;
            end
        end
    end

endmodule
