module tb_l2_cpu_exception;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 100000;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    channel_fwd_t noc_tx;
    channel_bwd_t noc_tx_bwd;
    channel_fwd_t noc_rx;
    channel_bwd_t noc_rx_bwd;

    logic        done, pass;
    logic [31:0] host_status;
    integer      cycle = 0;

    assign noc_tx_bwd.credit = '1;
    assign noc_rx = '0;

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(1),
        .PROGRAM_HEX("software/exception_trap_test.hex")
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .done(done),
        .pass(pass),
        .host_status(host_status),
        .shared_rd_req(),
        .shared_rd_addr(),
        .shared_rd_data(32'h0),
        .shared_rd_ack(1'b0),
        .shared_wr_req(),
        .shared_wr_addr(),
        .shared_wr_data(),
        .shared_wr_ack(1'b0)
    );

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;

            if (noc_tx.valid) begin
                $display("WARN: unexpected NoC TX during exception test src=%02h dst=%02h data=%08h",
                         noc_tx.flit.src_addr, noc_tx.flit.dst_addr, noc_tx.flit.payload[31:0]);
            end

            if (done) begin
                if (pass) begin
                    $display("\nPASS: exception trap flow completed");
                    $display("host_status=0x%08h cycles=%0d", host_status, cycle);
                end else begin
                    $display("\nFAIL: exception trap flow reported failure");
                    $display("host_status=0x%08h cycles=%0d", host_status, cycle);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: exception trap test host_status=0x%08h", host_status);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU exception trap test ===");
    end
endmodule
