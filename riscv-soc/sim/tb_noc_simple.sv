// Test NoC packet routing between CPU and Memory nodes
module tb_noc_simple;
    import noc_pkg::*;

    logic clk, rst_n;

    channel_fwd_t [15:0] local_in;
    channel_bwd_t [15:0] local_in_bwd;
    channel_fwd_t [15:0] local_out;
    channel_bwd_t [15:0] local_out_bwd;

    // DUT
    simple_mesh_noc u_noc (
        .clk(clk),
        .rst_n(rst_n),
        .local_in(local_in),
        .local_in_bwd(local_in_bwd),
        .local_out(local_out),
        .local_out_bwd(local_out_bwd)
    );

    // Clock
    initial clk = 0;
    always #5 clk = ~clk;

    // Init
    initial begin
        local_in = '{default: '0};
        local_out_bwd = '{default: '{credit: '1}};
    end

    // Test: CPU-0 (node 0x00) sends to MEM (node 0x20)
    initial begin
        rst_n = 0;
        repeat(4) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("[%0t] Send packet from CPU-0 to MEM", $time);
        local_in[0].valid = 1;
        local_in[0].flit.flit_type = FLIT_SINGLE;
        local_in[0].flit.src_addr = 8'h00;
        local_in[0].flit.dst_addr = 8'h20;
        local_in[0].flit.payload = 111'hDEADBEEF;
        local_in[0].vc_id = 2'b01;
        @(posedge clk);
        local_in[0].valid = 0;

        // Wait for delivery
        wait(local_out[8].valid);
        $display("[%0t] Received at MEM: payload=%h", $time, local_out[8].flit.payload);

        repeat(5) @(posedge clk);
        $finish;
    end

endmodule
