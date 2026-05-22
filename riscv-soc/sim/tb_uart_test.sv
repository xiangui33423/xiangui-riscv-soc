// ============================================================================
// Simple UART Output Test
// ============================================================================

module tb_uart_test;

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

    // Monitor UART writes
    always @(posedge clk) begin
        if (dmem_wvalid && dmem_wready && u_cpu.u_lsu.addr_reg == 64'h1000_0000) begin
            $write("%c", u_cpu.u_lsu.wdata_reg[7:0]);
        end
    end

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;

        // Load 'H' to x1, store to UART
        // addi x1, x0, 72 (H)
        u_imem.mem[0] = 8'h93; u_imem.mem[1] = 8'h00; u_imem.mem[2] = 8'h80; u_imem.mem[3] = 8'h04;
        // lui x2, 0x10000
        u_imem.mem[4] = 8'h37; u_imem.mem[5] = 8'h01; u_imem.mem[6] = 8'h00; u_imem.mem[7] = 8'h10;
        // sb x1, 0(x2)
        u_imem.mem[8] = 8'h23; u_imem.mem[9] = 8'h00; u_imem.mem[10] = 8'h11; u_imem.mem[11] = 8'h00;

        repeat(2) @(posedge clk);
        rst_n = 1;
        repeat(100) @(posedge clk);

        $display("\nTest completed");
        $finish;
    end

endmodule
