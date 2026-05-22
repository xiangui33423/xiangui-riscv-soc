// XY Routing Logic
module xy_router
    import noc_pkg::*;
(
    input  logic [3:0] cur_x,
    input  logic [3:0] cur_y,
    input  flit_t flit,
    output direction_t route_dir
);

    logic [3:0] dst_x, dst_y;

    assign dst_x = flit.dst_addr[3:0];
    assign dst_y = flit.dst_addr[7:4];

    always_comb begin
        if (dst_x == cur_x && dst_y == cur_y) begin
            route_dir = DIR_LOCAL;
        end else if (dst_x < cur_x) begin
            route_dir = DIR_WEST;
        end else if (dst_x > cur_x) begin
            route_dir = DIR_EAST;
        end else if (dst_y < cur_y) begin
            route_dir = DIR_SOUTH;
        end else begin
            route_dir = DIR_NORTH;
        end
    end

endmodule
