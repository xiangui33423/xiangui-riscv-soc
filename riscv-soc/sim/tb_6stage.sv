// ============================================================================
// 6-Stage Superscalar CPU Testbench
// ============================================================================

module tb_6stage;

    logic clk, rst_n;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;

    rv64_superscalar_6stage u_cpu (
        .clk(clk), .rst_n(rst_n),
        .imem_araddr(imem_araddr), .imem_arvalid(imem_arvalid), .imem_arready(imem_arready),
        .imem_rdata(imem_rdata), .imem_rvalid(imem_rvalid), .imem_rready(imem_rready),
        .dmem_araddr(dmem_araddr), .dmem_arvalid(dmem_arvalid), .dmem_arready(dmem_arready),
        .dmem_rdata(dmem_rdata), .dmem_rvalid(dmem_rvalid), .dmem_rready(dmem_rready),
        .dmem_awaddr(dmem_awaddr), .dmem_awvalid(dmem_awvalid), .dmem_awready(dmem_awready),
        .dmem_wdata(dmem_wdata), .dmem_wvalid(dmem_wvalid), .dmem_wready(dmem_wready),
        .dmem_bvalid(dmem_bvalid), .dmem_bready(dmem_bready)
    );

    simple_mem u_imem (
        .clk(clk), .rst_n(rst_n),
        .araddr(imem_araddr), .arvalid(imem_arvalid), .arready(imem_arready),
        .rdata(imem_rdata), .rvalid(imem_rvalid), .rready(imem_rready),
        .awaddr(64'h0), .awvalid(1'b0), .awready(),
        .wdata(128'h0), .wvalid(1'b0), .wready(),
        .bvalid(), .bready(1'b0)
    );

    simple_mem u_dmem (
        .clk(clk), .rst_n(rst_n),
        .araddr(dmem_araddr), .arvalid(dmem_arvalid), .arready(dmem_arready),
        .rdata(dmem_rdata), .rvalid(dmem_rvalid), .rready(dmem_rready),
        .awaddr(dmem_awaddr), .awvalid(dmem_awvalid), .awready(dmem_awready),
        .wdata(dmem_wdata), .wvalid(dmem_wvalid), .wready(dmem_wready),
        .bvalid(dmem_bvalid), .bready(dmem_bready)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;

        // Simple test: addi x1, x0, 5; addi x2, x1, 3; add x3, x1, x2
        u_imem.mem[0] = 8'h93; u_imem.mem[1] = 8'h00; u_imem.mem[2] = 8'h50; u_imem.mem[3] = 8'h00;
        u_imem.mem[4] = 8'h13; u_imem.mem[5] = 8'h81; u_imem.mem[6] = 8'h30; u_imem.mem[7] = 8'h00;
        u_imem.mem[8] = 8'hB3; u_imem.mem[9] = 8'h81; u_imem.mem[10] = 8'h20; u_imem.mem[11] = 8'h00;

        repeat(2) @(posedge clk);
        rst_n = 1;

        repeat(100) @(posedge clk);

        $display("Test completed");
        $display("x1 = %d (expected 5)", u_cpu.u_regfile.regs[1]);
        $display("x2 = %d (expected 8)", u_cpu.u_regfile.regs[2]);
        $display("x3 = %d (expected 13)", u_cpu.u_regfile.regs[3]);

        $finish;
    end

endmodule
