// ============================================================================
// L2 Cache Testbench
// ============================================================================

module tb_l2cache;
    logic clk, rst_n;
    logic [31:0] ic_araddr, dc_araddr, dc_awaddr;
    logic ic_arvalid, dc_arvalid, dc_awvalid;
    logic ic_arready, dc_arready, dc_awready;
    logic [127:0] ic_rdata, dc_rdata, dc_wdata;
    logic ic_rvalid, dc_rvalid, dc_wvalid, dc_bvalid;
    logic [15:0] dc_wstrb;
    logic [31:0] mem_araddr, mem_awaddr;
    logic [127:0] mem_rdata, mem_wdata;
    logic mem_arvalid, mem_awvalid, mem_wvalid, mem_rvalid, mem_bvalid;

    l2cache dut (.*);

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;
        ic_arvalid = 0;
        dc_arvalid = 0;
        dc_awvalid = 0;
        mem_rvalid = 0;
        mem_bvalid = 0;
        #20 rst_n = 1;

        // Test ICache read
        #10 ic_araddr = 32'h1000;
        ic_arvalid = 1;
        #10 ic_arvalid = 0;

        #100 $display("L2 Cache test completed");
        $finish;
    end
endmodule
