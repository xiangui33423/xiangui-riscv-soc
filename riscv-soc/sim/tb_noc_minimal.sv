// Minimal NoC test - direct packet injection
module tb_noc_minimal;
    import noc_pkg::*;

    logic clk, rst_n;
    channel_fwd_t [15:0] local_in, local_out;
    channel_bwd_t [15:0] local_in_bwd, local_out_bwd;

    mesh_noc_top dut (.*);

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    initial begin
        $dumpfile("noc_test.vcd");
        $dumpvars(0, tb_noc_minimal);

        rst_n = 0;
        local_in = '{default: '0};
        local_out_bwd = '{default: '{credit: '1}};

        repeat(10) @(posedge clk);
        rst_n = 1;

        // Node 0 sends to itself (loopback test)
        @(posedge clk);
        local_in[0].valid = 1'b1;
        local_in[0].flit.flit_type = FLIT_SINGLE;
        local_in[0].flit.src_addr = 8'h00;
        local_in[0].flit.dst_addr = 8'h00;
        local_in[0].flit.payload = 110'hDEADBEEF;
        local_in[0].vc_id = 2'b01;

        @(posedge clk);
        local_in[0].valid = 1'b0;

        repeat(50) @(posedge clk);
        $display("Test completed");
        $finish;
    end

    always @(posedge clk) begin
        if (local_out[0].valid) begin
            $display("T=%0t Node 0 RX: payload=%h", $time, local_out[0].flit.payload);
        end
    end

endmodule
