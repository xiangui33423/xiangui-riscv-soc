// Simplified router node with one-flit-per-port, one-hop-per-cycle forwarding.
module router_node
    import noc_pkg::*;
#(
    parameter int X_COORD = 0,
    parameter int Y_COORD = 0
)(
    input  logic clk,
    input  logic rst_n,

    input  channel_fwd_t [4:0] in_fwd,
    output channel_bwd_t [4:0] in_bwd,

    output channel_fwd_t [4:0] out_fwd,
    input  channel_bwd_t [4:0] out_bwd
);

    channel_fwd_t next_out_fwd [4:0];

    function automatic int route_port(input flit_t flit);
        logic [3:0] dst_x, dst_y;
        begin
            dst_x = flit.dst_addr[3:0];
            dst_y = flit.dst_addr[7:4];
            if ((dst_x == X_COORD[3:0]) && (dst_y == Y_COORD[3:0]))
                route_port = 4;  // local
            else if (dst_x < X_COORD[3:0])
                route_port = 3;  // west
            else if (dst_x > X_COORD[3:0])
                route_port = 2;  // east
            else if (dst_y < Y_COORD[3:0])
                route_port = 1;  // south
            else
                route_port = 0;  // north
        end
    endfunction

    always_comb begin : comb_route
        logic [4:0] out_used;
        int in_port;
        int dst_port;

        out_used = 5'b0;
        for (int p = 0; p < 5; p++) begin
            next_out_fwd[p] = '0;
        end

        // Fixed-priority arbitration per output port.
        for (in_port = 0; in_port < 5; in_port++) begin
            if (in_fwd[in_port].valid) begin
                dst_port = route_port(in_fwd[in_port].flit);
                if (!out_used[dst_port]) begin
                    next_out_fwd[dst_port] = in_fwd[in_port];
                    out_used[dst_port] = 1'b1;
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int p = 0; p < 5; p++)
                out_fwd[p] <= '0;
        end else begin
            for (int p = 0; p < 5; p++)
                out_fwd[p] <= next_out_fwd[p];
        end
    end

    // Keep the demo NoC permissive: always advertise credits upstream.
    genvar gb;
    generate
        for (gb = 0; gb < 5; gb++) begin : gen_credit
            assign in_bwd[gb].credit = '1;
        end
    endgenerate

endmodule
