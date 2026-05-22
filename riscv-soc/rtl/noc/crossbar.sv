// Simplified crossbar
module crossbar
    import noc_pkg::*;
(
    input  logic clk,
    input  logic rst_n,
    input  flit_t [4:0] in_flit,
    input  logic  [4:0] in_valid,
    input  direction_t [4:0] in_route,
    output flit_t [4:0] out_flit,
    output logic  [4:0] out_valid,
    input  logic  [4:0] out_ready
);

    assign out_flit = in_flit;
    assign out_valid = in_valid;

endmodule
