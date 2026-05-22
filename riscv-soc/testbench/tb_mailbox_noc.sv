module tb_mailbox_noc;
    import noc_pkg::*;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    logic [31:0] addr0, wdata0, rdata0;
    logic        we0, req0, ack0, irq0;
    logic [31:0] addr1, wdata1, rdata1;
    logic        we1, req1, ack1, irq1;

    channel_fwd_t tx0, tx1;
    channel_bwd_t tx0_bwd, tx1_bwd;
    channel_fwd_t rx0, rx1;
    channel_bwd_t rx0_bwd, rx1_bwd;

    mailbox_noc #(
        .NODE_ADDR(8'h00),
        .RESET_TX_DEST(8'h11)
    ) u_mb0 (
        .clk(clk),
        .rst_n(rst_n),
        .addr(addr0),
        .wdata(wdata0),
        .we(we0),
        .req(req0),
        .rdata(rdata0),
        .ack(ack0),
        .irq(irq0),
        .noc_tx(tx0),
        .noc_tx_bwd(tx0_bwd),
        .noc_rx(rx0),
        .noc_rx_bwd(rx0_bwd)
    );

    mailbox_noc #(
        .NODE_ADDR(8'h11),
        .RESET_TX_DEST(8'h00)
    ) u_mb1 (
        .clk(clk),
        .rst_n(rst_n),
        .addr(addr1),
        .wdata(wdata1),
        .we(we1),
        .req(req1),
        .rdata(rdata1),
        .ack(ack1),
        .irq(irq1),
        .noc_tx(tx1),
        .noc_tx_bwd(tx1_bwd),
        .noc_rx(rx1),
        .noc_rx_bwd(rx1_bwd)
    );

    assign tx0_bwd.credit = '1;
    assign tx1_bwd.credit = '1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx0 <= '0;
            rx1 <= '0;
        end else begin
            rx0 <= tx1;
            rx1 <= tx0;
        end
    end

    task automatic write0(input [31:0] a, input [31:0] d);
        begin
            @(negedge clk);
            addr0 <= a;
            wdata0 <= d;
            we0 <= 1'b1;
            req0 <= 1'b1;
            @(posedge clk);
            if (!ack0) begin
                $display("FAIL: mailbox0 write did not ack addr=0x%08h", a);
                $finish;
            end
            @(negedge clk);
            req0 <= 1'b0;
            we0 <= 1'b0;
            addr0 <= 32'h0;
            wdata0 <= 32'h0;
        end
    endtask

    task automatic write1(input [31:0] a, input [31:0] d);
        begin
            @(negedge clk);
            addr1 <= a;
            wdata1 <= d;
            we1 <= 1'b1;
            req1 <= 1'b1;
            @(posedge clk);
            if (!ack1) begin
                $display("FAIL: mailbox1 write did not ack addr=0x%08h", a);
                $finish;
            end
            @(negedge clk);
            req1 <= 1'b0;
            we1 <= 1'b0;
            addr1 <= 32'h0;
            wdata1 <= 32'h0;
        end
    endtask

    task automatic read0(input [31:0] a, output [31:0] d);
        begin
            @(negedge clk);
            addr0 <= a;
            we0 <= 1'b0;
            req0 <= 1'b1;
            @(posedge clk);
            if (!ack0) begin
                $display("FAIL: mailbox0 read did not ack addr=0x%08h", a);
                $finish;
            end
            d = rdata0;
            @(negedge clk);
            req0 <= 1'b0;
            addr0 <= 32'h0;
        end
    endtask

    task automatic read1(input [31:0] a, output [31:0] d);
        begin
            @(negedge clk);
            addr1 <= a;
            we1 <= 1'b0;
            req1 <= 1'b1;
            @(posedge clk);
            if (!ack1) begin
                $display("FAIL: mailbox1 read did not ack addr=0x%08h", a);
                $finish;
            end
            d = rdata1;
            @(negedge clk);
            req1 <= 1'b0;
            addr1 <= 32'h0;
        end
    endtask

    reg [31:0] tmp;

    initial begin
        addr0 = '0; wdata0 = '0; we0 = 1'b0; req0 = 1'b0;
        addr1 = '0; wdata1 = '0; we1 = 1'b0; req1 = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        read0(32'h0000_0008, tmp);
        if (tmp[1:0] != 2'b10) begin
            $display("FAIL: mailbox0 reset status unexpected: 0x%08h", tmp);
            $finish;
        end

        write0(32'h0000_0004, 32'h0000_0011);
        write1(32'h0000_0004, 32'h0000_0000);

        write0(32'h0000_0000, 32'hCAFE_BABE);
        repeat (2) @(posedge clk);

        read1(32'h0000_0008, tmp);
        if (!tmp[0]) begin
            $display("FAIL: mailbox1 did not see RX valid, status=0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_0010, tmp);
        if (tmp[7:0] != 8'h00) begin
            $display("FAIL: mailbox1 RX source mismatch: 0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_000C, tmp);
        if (tmp != 32'hCAFE_BABE) begin
            $display("FAIL: mailbox1 RX payload mismatch: 0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_0008, tmp);
        if (tmp[0]) begin
            $display("FAIL: mailbox1 RX valid not cleared after pop: 0x%08h", tmp);
            $finish;
        end

        write0(32'h0000_0000, 32'h1111_2222);
        write0(32'h0000_0000, 32'h3333_4444);
        repeat (3) @(posedge clk);

        read1(32'h0000_0008, tmp);
        if (!tmp[0] || tmp[2]) begin
            $display("FAIL: mailbox1 did not queue back-to-back packets, status=0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_0010, tmp);
        if (tmp[7:0] != 8'h00) begin
            $display("FAIL: mailbox1 queued packet #0 source mismatch: 0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_000C, tmp);
        if (tmp != 32'h1111_2222) begin
            $display("FAIL: mailbox1 queued packet #0 payload mismatch: 0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_0010, tmp);
        if (tmp[7:0] != 8'h00) begin
            $display("FAIL: mailbox1 queued packet #1 source mismatch: 0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_000C, tmp);
        if (tmp != 32'h3333_4444) begin
            $display("FAIL: mailbox1 queued packet #1 payload mismatch: 0x%08h", tmp);
            $finish;
        end

        read1(32'h0000_0008, tmp);
        if (tmp[0] || tmp[2]) begin
            $display("FAIL: mailbox1 queue/overflow state not cleared after draining packets: 0x%08h", tmp);
            $finish;
        end

        write1(32'h0000_0000, 32'h1122_3344);
        repeat (2) @(posedge clk);

        read0(32'h0000_000C, tmp);
        if (tmp != 32'h1122_3344) begin
            $display("FAIL: mailbox0 RX payload mismatch: 0x%08h", tmp);
            $finish;
        end

        $display("PASS: mailbox_noc peripheral register/API test passed");
        $finish;
    end
endmodule
