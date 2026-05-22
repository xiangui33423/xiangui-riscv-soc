// Simplified 4x4 mesh-like NoC model for verification.
// - One in-flight packet slot per source node
// - Delivery latency = Manhattan distance in hops (minimum 1 cycle)
// - One packet can be delivered to a given destination per cycle
module simple_mesh_noc
    import noc_pkg::*;
(
    input  logic clk,
    input  logic rst_n,

    input  channel_fwd_t [15:0] local_in,
    output channel_bwd_t [15:0] local_in_bwd,
    output channel_fwd_t [15:0] local_out,
    input  channel_bwd_t [15:0] local_out_bwd
);

    channel_fwd_t inflight_pkt [0:15];
    logic         inflight_valid [0:15];
    int unsigned  inflight_delay [0:15];

    function automatic int unsigned node_x(input int unsigned node_id);
        begin
            node_x = node_id % 4;
        end
    endfunction

    function automatic int unsigned node_y(input int unsigned node_id);
        begin
            node_y = node_id / 4;
        end
    endfunction

    function automatic int unsigned dst_node(input channel_fwd_t pkt);
        int unsigned dst_x;
        int unsigned dst_y;
        begin
            dst_y = int'(pkt.flit.dst_addr[7:4]);
            dst_x = int'(pkt.flit.dst_addr[3:0]);
            dst_node = dst_y * 4 + dst_x;
        end
    endfunction

    function automatic int unsigned hop_count(input int unsigned src, input channel_fwd_t pkt);
        integer dx, dy;
        int unsigned dst;
        begin
            dst = dst_node(pkt);
            dx = node_x(src) - node_x(dst);
            dy = node_y(src) - node_y(dst);
            if (dx < 0) dx = -dx;
            if (dy < 0) dy = -dy;
            hop_count = dx + dy;
            if (hop_count == 0)
                hop_count = 1;
        end
    endfunction

    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : gen_credit
            assign local_in_bwd[g].credit = {NUM_VC{!inflight_valid[g]}};
        end
    endgenerate

    integer i;
    integer s;
    integer d;
    logic [15:0] dst_taken;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 16; i = i + 1) begin
                inflight_pkt[i]   <= '0;
                inflight_valid[i] <= 1'b0;
                inflight_delay[i] <= '0;
                local_out[i]      <= '0;
            end
        end else begin
            for (i = 0; i < 16; i = i + 1)
                local_out[i] <= '0;

            dst_taken = 16'h0000;

            // Advance / deliver in-flight packets.
            for (s = 0; s < 16; s = s + 1) begin
                if (inflight_valid[s]) begin
                    if (inflight_delay[s] != 0) begin
                        inflight_delay[s] <= inflight_delay[s] - 1'b1;
                    end else begin
                        d = dst_node(inflight_pkt[s]);
                        if (!dst_taken[d] && (&local_out_bwd[d].credit)) begin
                            local_out[d] <= inflight_pkt[s];
                            inflight_valid[s] <= 1'b0;
                            dst_taken[d] = 1'b1;
                        end
                    end
                end
            end

            // Accept new injections.
            for (s = 0; s < 16; s = s + 1) begin
                if (!inflight_valid[s] && local_in[s].valid) begin
                    inflight_pkt[s]   <= local_in[s];
                    inflight_valid[s] <= 1'b1;
                    inflight_delay[s] <= hop_count(s, local_in[s]) - 1'b1;
                end
            end
        end
    end

endmodule
