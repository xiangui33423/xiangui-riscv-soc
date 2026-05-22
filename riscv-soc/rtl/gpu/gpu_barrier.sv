// GPU Barrier - Synchronization primitive for warps
module gpu_barrier
    import gpu_pkg::*;
(
    input  logic clk,
    input  logic rst_n,

    // Barrier signals
    input  logic [NUM_CORES-1:0] barrier_req,
    output logic                 barrier_ack,
    input  logic                 barrier_reset
);

    logic [NUM_CORES-1:0] arrived;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            arrived <= '0;
        end else if (barrier_reset) begin
            arrived <= '0;
        end else begin
            arrived <= arrived | barrier_req;
        end
    end

    assign barrier_ack = (&arrived);

endmodule
