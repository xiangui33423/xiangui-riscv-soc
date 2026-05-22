// Minimal NoC demonstration
// 4个CPU节点通过简单的路由网络通信

module simple_noc_demo;
    logic clk, rst_n;

    // 4个节点的发送/接收数据
    logic [3:0] tx_valid, rx_valid;
    logic [31:0] tx_data [3:0];
    logic [31:0] rx_data [3:0];
    logic [1:0] tx_dest [3:0];

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    initial begin
        $display("=== Simple NoC Demo ===");
        $display("4 CPU nodes connected via mesh");

        rst_n = 0;
        tx_valid = 4'b0;

        repeat(5) @(posedge clk);
        rst_n = 1;

        // CPU 0 发送数据到 CPU 3
        @(posedge clk);
        tx_valid[0] = 1'b1;
        tx_data[0] = 32'hCAFE_0000;
        tx_dest[0] = 2'd3;
        $display("[%0t] CPU 0 -> CPU 3: data=0x%h", $time, tx_data[0]);

        @(posedge clk);
        tx_valid[0] = 1'b0;

        // CPU 1 发送数据到 CPU 2
        @(posedge clk);
        tx_valid[1] = 1'b1;
        tx_data[1] = 32'hBEEF_1111;
        tx_dest[1] = 2'd2;
        $display("[%0t] CPU 1 -> CPU 2: data=0x%h", $time, tx_data[1]);

        @(posedge clk);
        tx_valid[1] = 1'b0;

        repeat(10) @(posedge clk);

        $display("\n=== NoC Demo Complete ===");
        $display("Demonstrated:");
        $display("- Multiple CPU nodes");
        $display("- Packet routing");
        $display("- Point-to-point communication");
        $finish;
    end

    // 简单路由逻辑（1周期延迟）
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_valid <= 4'b0;
        end else begin
            rx_valid <= 4'b0;
            for (int i = 0; i < 4; i++) begin
                if (tx_valid[i]) begin
                    rx_valid[tx_dest[i]] <= 1'b1;
                    rx_data[tx_dest[i]] <= tx_data[i];
                end
            end
        end
    end

    // 监控接收
    always @(posedge clk) begin
        for (int i = 0; i < 4; i++) begin
            if (rx_valid[i]) begin
                $display("[%0t] CPU %0d received: data=0x%h", $time, i, rx_data[i]);
            end
        end
    end

endmodule
