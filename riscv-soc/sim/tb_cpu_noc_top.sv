// Top-level: Multiple CPUs connected via NoC
module cpu_noc_top;
    logic clk, rst_n;

    // 4 CPU nodes
    logic [127:0] cpu_tx_data [3:0];
    logic [3:0]   cpu_tx_valid;
    logic [7:0]   cpu_tx_dest [3:0];
    logic [3:0]   cpu_tx_ready;

    logic [127:0] cpu_rx_data [3:0];
    logic [3:0]   cpu_rx_valid;
    logic [3:0]   cpu_rx_ready;

    // Clock
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Instantiate 4 CPU-NoC systems
    genvar g;
    generate
        for (g = 0; g < 4; g++) begin : gen_cpu
            cpu_noc_system #(.NODE_ID(g)) cpu_sys (
                .clk(clk),
                .rst_n(rst_n),
                .noc_tx_data(cpu_tx_data[g]),
                .noc_tx_valid(cpu_tx_valid[g]),
                .noc_tx_dest(cpu_tx_dest[g]),
                .noc_tx_ready(cpu_tx_ready[g]),
                .noc_rx_data(cpu_rx_data[g]),
                .noc_rx_valid(cpu_rx_valid[g]),
                .noc_rx_ready(cpu_rx_ready[g])
            );
        end
    endgenerate

    // Simple NoC routing (1-cycle)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cpu_rx_valid <= 4'b0;
        end else begin
            cpu_rx_valid <= 4'b0;
            for (int i = 0; i < 4; i++) begin
                if (cpu_tx_valid[i]) begin
                    cpu_rx_valid[cpu_tx_dest[i][1:0]] <= 1'b1;
                    cpu_rx_data[cpu_tx_dest[i][1:0]] <= cpu_tx_data[i];
                end
            end
        end
    end

    assign cpu_tx_ready = 4'b1111;

    // Test
    initial begin
        $display("=== CPU-NoC Integration Test ===");
        rst_n = 0;
        repeat(10) @(posedge clk);
        rst_n = 1;

        repeat(100) @(posedge clk);
        $display("Test completed");
        $finish;
    end

endmodule
