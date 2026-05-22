// GPU Testbench - Extended functionality test
module tb_gpu;
    import noc_pkg::*;
    import gpu_pkg::*;

    logic clk;
    logic rst_n;

    channel_fwd_t noc_tx, noc_rx;
    channel_bwd_t noc_tx_bwd, noc_rx_bwd;

    // DUT
    gpu_top #(
        .NODE_ID(8'h22)
    ) u_gpu (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .direct_ctrl_en(1'b0),
        .direct_cmd(CMD_NOP),
        .direct_cmd_data(32'h0),
        .direct_cmd_valid(1'b0),
        .direct_status_data(),
        .direct_gpu_busy(),
        .mem_araddr(),
        .mem_arvalid(),
        .mem_arready(1'b0),
        .mem_rdata(128'h0),
        .mem_rvalid(1'b0),
        .mem_rready(),
        .mem_awaddr(),
        .mem_awvalid(),
        .mem_awready(1'b0),
        .mem_wdata(),
        .mem_wstrb(),
        .mem_wvalid(),
        .mem_wready(1'b0),
        .mem_bvalid(1'b0),
        .mem_bready(),
        .cache_inv_valid(),
        .cache_inv_addr(),
        .cache_inv_ready(1'b1)
    );

    // Clock
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test
    initial begin
        rst_n = 0;
        noc_rx.valid = 0;
        noc_tx_bwd.credit = '1;

        #20 rst_n = 1;
        #10;

        $display("=== GPU Test Start ===");

        // Test 1: Simple ADD
        $display("Test 1: Vector ADD");
        send_cmd(CMD_LOAD_PROG, 32'd3);  // Program size
        #10;
        send_cmd(CMD_LOAD_PROG, 32'h0400_0021);  // ADD r1, r0, r0
        #10;
        send_cmd(CMD_LOAD_PROG, 32'hFC00_0000);  // HALT
        #10;
        send_cmd(CMD_LAUNCH, 32'h0);
        #200;

        // Test 2: Shared memory
        $display("Test 2: Shared Memory");
        send_cmd(CMD_LOAD_PROG, 32'd4);
        #10;
        send_cmd(CMD_LOAD_PROG, 32'h4C00_0021);  // STORESH [r0], r1
        #10;
        send_cmd(CMD_LOAD_PROG, 32'h4800_0042);  // LOADSH r2, [r0]
        #10;
        send_cmd(CMD_LOAD_PROG, 32'hFC00_0000);  // HALT
        #10;
        send_cmd(CMD_LAUNCH, 32'h0);
        #200;

        // Test 3: Barrier sync
        $display("Test 3: Barrier Sync");
        send_cmd(CMD_LOAD_PROG, 32'd3);
        #10;
        send_cmd(CMD_LOAD_PROG, 32'h8000_0000);  // BARRIER
        #10;
        send_cmd(CMD_LOAD_PROG, 32'hFC00_0000);  // HALT
        #10;
        send_cmd(CMD_LAUNCH, 32'h0);
        #300;

        $display("=== GPU Test Completed ===");
        $finish;
    end

    task send_cmd(input [3:0] cmd, input [31:0] data);
        noc_rx.valid = 1;
        noc_rx.flit.flit_type = FLIT_SINGLE;
        noc_rx.flit.src_addr = 8'h00;
        noc_rx.flit.dst_addr = 8'h22;
        noc_rx.flit.payload = {cmd, 28'h0, data, 46'h0};
        noc_rx.vc_id = 2'b01;
        @(posedge clk);
        noc_rx.valid = 0;
    endtask

endmodule
