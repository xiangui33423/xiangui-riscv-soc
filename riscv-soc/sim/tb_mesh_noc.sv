// Simple testbench for Mesh NoC
module tb_mesh_noc;
    import noc_pkg::*;

    logic clk, rst_n;

    // Local interfaces
    channel_fwd_t [15:0] local_in;
    channel_bwd_t [15:0] local_in_bwd;
    channel_fwd_t [15:0] local_out;
    channel_bwd_t [15:0] local_out_bwd;

    // DUT
    mesh_noc_top dut (.*);

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test stimulus
    initial begin
        rst_n = 0;
        local_in = '0;
        local_out_bwd = '0;

        repeat(5) @(posedge clk);
        rst_n = 1;

        // Send packet from node 0 to node 15
        @(posedge clk);
        local_in[0].valid = 1'b1;
        local_in[0].flit.flit_type = FLIT_SINGLE;
        local_in[0].flit.src_addr = 8'h00;  // (0,0)
        local_in[0].flit.dst_addr = 8'h33;  // (3,3)
        local_in[0].flit.payload = 110'hDEADBEEF;
        local_in[0].vc_id = 2'b01;

        @(posedge clk);
        local_in[0].valid = 1'b0;

        repeat(50) @(posedge clk);

        $display("Test completed");
        $finish;
    end

    // Monitor
    always @(posedge clk) begin
        for (int i = 0; i < 16; i++) begin
            if (local_out[i].valid) begin
                $display("T=%0t Node %0d received: src=%h dst=%h payload=%h",
                         $time, i, local_out[i].flit.src_addr,
                         local_out[i].flit.dst_addr, local_out[i].flit.payload);
            end
        end
    end

endmodule
