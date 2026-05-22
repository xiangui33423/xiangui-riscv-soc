// Testbench: Multiple CPUs connected to Mesh NoC
module tb_cpu_noc;
    import noc_pkg::*;

    logic clk, rst_n;

    // NoC interfaces
    channel_fwd_t [15:0] noc_local_in;
    channel_bwd_t [15:0] noc_local_in_bwd;
    channel_fwd_t [15:0] noc_local_out;
    channel_bwd_t [15:0] noc_local_out_bwd;

    // CPU interfaces
    logic [15:0]        cpu_req_valid, cpu_req_ready;
    logic [15:0][63:0]  cpu_req_addr, cpu_req_data;
    logic [15:0]        cpu_req_we;
    logic [15:0]        cpu_resp_valid, cpu_resp_ready;
    logic [15:0][63:0]  cpu_resp_data;

    // Clock
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // NoC instance
    mesh_noc_top noc (
        .clk(clk),
        .rst_n(rst_n),
        .local_in(noc_local_in),
        .local_in_bwd(noc_local_in_bwd),
        .local_out(noc_local_out),
        .local_out_bwd(noc_local_out_bwd)
    );

    // Instantiate 4 test CPUs (nodes 0,5,10,15)
    genvar g;
    generate
        for (g = 0; g < 16; g++) begin : gen_cpu
            if (g == 0 || g == 5 || g == 10 || g == 15) begin
                test_cpu #(.NODE_ID(g)) cpu (
                    .clk(clk),
                    .rst_n(rst_n),
                    .req_valid(cpu_req_valid[g]),
                    .req_ready(cpu_req_ready[g]),
                    .req_addr(cpu_req_addr[g]),
                    .req_data(cpu_req_data[g]),
                    .req_we(cpu_req_we[g]),
                    .resp_valid(cpu_resp_valid[g]),
                    .resp_ready(cpu_resp_ready[g]),
                    .resp_data(cpu_resp_data[g])
                );

                cpu_noc_adapter #(.NODE_ID(g)) adapter (
                    .clk(clk),
                    .rst_n(rst_n),
                    .cpu_req_valid(cpu_req_valid[g]),
                    .cpu_req_ready(cpu_req_ready[g]),
                    .cpu_req_addr(cpu_req_addr[g]),
                    .cpu_req_data(cpu_req_data[g]),
                    .cpu_req_we(cpu_req_we[g]),
                    .cpu_resp_valid(cpu_resp_valid[g]),
                    .cpu_resp_ready(cpu_resp_ready[g]),
                    .cpu_resp_data(cpu_resp_data[g]),
                    .noc_tx(noc_local_in[g]),
                    .noc_tx_bwd(noc_local_in_bwd[g]),
                    .noc_rx(noc_local_out[g]),
                    .noc_rx_bwd(noc_local_out_bwd[g])
                );
            end else begin
                assign noc_local_in[g] = '0;
                assign noc_local_out_bwd[g] = '1;
                assign cpu_req_valid[g] = 0;
                assign cpu_resp_ready[g] = 1;
            end
        end
    endgenerate

    // Test control
    initial begin
        $dumpfile("tb_cpu_noc.vcd");
        $dumpvars(0, tb_cpu_noc);

        rst_n = 0;
        repeat(10) @(posedge clk);
        rst_n = 1;

        $display("=== NoC CPU Test Started ===");
        $display("Active CPUs: Node 0, 5, 10, 15");

        repeat(200) @(posedge clk);

        $display("=== Test Completed ===");
        $finish;
    end

    // Monitor NoC traffic
    int pkt_count = 0;
    always @(posedge clk) begin
        for (int i = 0; i < 16; i++) begin
            if (noc_local_out[i].valid) begin
                pkt_count++;
                $display("[%0t] Node %0d RX: src=%h dst=%h data=%h",
                         $time, i,
                         noc_local_out[i].flit.src_addr,
                         noc_local_out[i].flit.dst_addr,
                         noc_local_out[i].flit.payload[63:0]);
            end
        end
    end

    final begin
        $display("Total packets received: %0d", pkt_count);
    end

endmodule
