// 4x4 Mesh NoC Top Module
module mesh_noc_top
    import noc_pkg::*;
(
    input  logic clk,
    input  logic rst_n,

    // Local node interfaces (16 nodes)
    input  channel_fwd_t [15:0] local_in,
    output channel_bwd_t [15:0] local_in_bwd,
    output channel_fwd_t [15:0] local_out,
    input  channel_bwd_t [15:0] local_out_bwd
);

    channel_fwd_t router_in     [0:3][0:3][0:4];
    channel_bwd_t router_in_bwd [0:3][0:3][0:4];
    channel_fwd_t router_out    [0:3][0:3][0:4];
    channel_bwd_t router_out_bwd[0:3][0:3][0:4];

    genvar y, x;
    generate
        for (y = 0; y < 4; y = y + 1) begin : gen_y
            for (x = 0; x < 4; x = x + 1) begin : gen_x
                localparam int NODE = y * 4 + x;

                // Local port wiring.
                assign router_in[y][x][4]   = local_in[NODE];
                assign local_in_bwd[NODE]   = router_in_bwd[y][x][4];
                assign local_out[NODE]      = router_out[y][x][4];
                assign router_out_bwd[y][x][4] = local_out_bwd[NODE];

                // Neighbour links.
                if (y < 3) begin : gen_north
                    assign router_in[y][x][0] = router_out[y+1][x][1];
                end else begin : gen_north_edge
                    assign router_in[y][x][0] = '0;
                end

                if (y > 0) begin : gen_south
                    assign router_in[y][x][1] = router_out[y-1][x][0];
                end else begin : gen_south_edge
                    assign router_in[y][x][1] = '0;
                end

                if (x < 3) begin : gen_east
                    assign router_in[y][x][2] = router_out[y][x+1][3];
                end else begin : gen_east_edge
                    assign router_in[y][x][2] = '0;
                end

                if (x > 0) begin : gen_west
                    assign router_in[y][x][3] = router_out[y][x-1][2];
                end else begin : gen_west_edge
                    assign router_in[y][x][3] = '0;
                end

                // Demo fabric keeps credits always available on transit links.
                assign router_out_bwd[y][x][0].credit = '1;
                assign router_out_bwd[y][x][1].credit = '1;
                assign router_out_bwd[y][x][2].credit = '1;
                assign router_out_bwd[y][x][3].credit = '1;

                router_node #(
                    .X_COORD(x),
                    .Y_COORD(y)
                ) router (
                    .clk(clk),
                    .rst_n(rst_n),
                    .in_fwd(router_in[y][x]),
                    .in_bwd(router_in_bwd[y][x]),
                    .out_fwd(router_out[y][x]),
                    .out_bwd(router_out_bwd[y][x])
                );
            end
        end
    endgenerate

endmodule
