// ============================================================================
// Testbench for RV64 Superscalar CPU with Cache and Branch Prediction
// ============================================================================

module tb_rv64_cached;

    logic clk, rst_n;

    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic imem_arvalid, dmem_arvalid, dmem_awvalid;
    logic imem_arready, dmem_arready, dmem_awready;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_rvalid, dmem_rvalid, dmem_wvalid;
    logic imem_rready, dmem_rready, dmem_wready;
    logic dmem_bvalid, dmem_bready;

    // Simple memory model
    logic [127:0] mem [1024];

    rv64_superscalar_6stage_cached dut (.*);

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;
        imem_arready = 1;
        dmem_arready = 1;
        dmem_awready = 1;
        dmem_wready = 1;
        #20 rst_n = 1;
        #1000 $finish;
    end

    // Simple memory response
    always_ff @(posedge clk) begin
        imem_rvalid <= imem_arvalid;
        dmem_rvalid <= dmem_arvalid;
        dmem_bvalid <= dmem_awvalid && dmem_wvalid;
        if (imem_arvalid) imem_rdata <= mem[imem_araddr[15:4]];
        if (dmem_arvalid) dmem_rdata <= mem[dmem_araddr[15:4]];
    end

endmodule
