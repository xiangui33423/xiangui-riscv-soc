// ============================================================================
// Security Island Testbench
// ============================================================================
module tb_security_island
    import noc_pkg::*;
();

    logic clk;
    logic rst_n;

    channel_fwd_t sec_tx, sec_rx;
    channel_bwd_t sec_tx_bwd, sec_rx_bwd;

    // ========================================================================
    // DUT Instantiation
    // ========================================================================
    security_island #(
        .NODE_ID(8'h11),
        .MEM_NODE_ID(8'hF0)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(sec_tx),
        .noc_tx_bwd(sec_tx_bwd),
        .noc_rx(sec_rx),
        .noc_rx_bwd(sec_rx_bwd)
    );

    // ========================================================================
    // Clock Generation
    // ========================================================================
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // ========================================================================
    // Test Stimulus
    // ========================================================================
    initial begin
        rst_n = 0;
        sec_rx.valid = 0;
        sec_tx_bwd.credit = 2'b11;

        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        // Test 1: Legal access to normal memory (0x1000_0000)
        $display("[%0t] Test 1: Legal read to 0x1000_0000", $time);
        send_request(8'h00, 1'b0, 32'h1000_0000, 32'h0, 4'h0);
        wait_and_check_forward();

        // Test 2: Legal write to normal memory
        $display("[%0t] Test 2: Legal write to 0x2000_0000", $time);
        send_request(8'h00, 1'b1, 32'h2000_0000, 32'hABCD_1234, 4'hF);
        wait_and_check_forward();

        // Test 3: CPU access to secure region (should pass)
        $display("[%0t] Test 3: CPU read secure region 0x8000_0000", $time);
        send_request(8'h00, 1'b0, 32'h8000_0000, 32'h0, 4'h0);
        wait_and_check_forward();

        // Test 4: GPU access to secure region (should deny)
        $display("[%0t] Test 4: GPU read secure region 0x8000_0000", $time);
        send_request(8'h22, 1'b0, 32'h8000_0000, 32'h0, 4'h0);
        wait_and_check_deny();

        // Test 5: Write to read-only region (should deny)
        $display("[%0t] Test 5: Write to read-only 0x9000_0000", $time);
        send_request(8'h00, 1'b1, 32'h9000_0000, 32'h1234, 4'hF);
        wait_and_check_deny();

        repeat(10) @(posedge clk);
        $display("[%0t] All tests completed", $time);
        $finish;
    end

    // ========================================================================
    // Helper Tasks
    // ========================================================================
    task send_request(
        input logic [7:0] src,
        input logic we,
        input logic [31:0] addr,
        input logic [31:0] wdata,
        input logic [3:0] wstrb
    );
        @(posedge clk);
        sec_rx.valid = 1'b1;
        sec_rx.flit.flit_type = FLIT_SINGLE;
        sec_rx.flit.src_addr = src;
        sec_rx.flit.dst_addr = 8'h11;
        sec_rx.flit.payload[109] = we;
        sec_rx.flit.payload[108:77] = addr;
        sec_rx.flit.payload[76:45] = wdata;
        sec_rx.flit.payload[44:41] = wstrb;
        sec_rx.vc_id = 2'b01;
        @(posedge clk);
        sec_rx.valid = 1'b0;
    endtask

    task wait_and_check_forward();
        repeat(3) @(posedge clk);
        if (sec_tx.valid && sec_tx.flit.dst_addr == 8'hF0) begin
            $display("  PASS: Request forwarded to memory");
        end else begin
            $display("  FAIL: Request not forwarded");
        end
        @(posedge clk);
    endtask

    task wait_and_check_deny();
        repeat(3) @(posedge clk);
        if (sec_tx.valid && sec_tx.flit.payload[40:9] == 32'hDEAD_BEEF) begin
            $display("  PASS: Access denied with error response");
        end else begin
            $display("  FAIL: Expected denial");
        end
        @(posedge clk);
    endtask

endmodule
