// ============================================================================
// RV64 CPU Testbench
// ============================================================================

module tb_rv64_cpu;

    logic clk, rst_n;
    logic [63:0] mem_araddr, mem_awaddr;
    logic mem_arvalid, mem_arready, mem_rvalid, mem_rready;
    logic [127:0] mem_rdata, mem_wdata;
    logic mem_awvalid, mem_awready, mem_wvalid, mem_wready, mem_bvalid, mem_bready;
    logic timer_irq, uart_tx;

    rv64_cpu_top u_cpu (
        .clk(clk), .rst_n(rst_n),
        .mem_araddr(mem_araddr), .mem_arvalid(mem_arvalid), .mem_arready(mem_arready),
        .mem_rdata(mem_rdata), .mem_rvalid(mem_rvalid), .mem_rready(mem_rready),
        .mem_awaddr(mem_awaddr), .mem_awvalid(mem_awvalid), .mem_awready(mem_awready),
        .mem_wdata(mem_wdata), .mem_wvalid(mem_wvalid), .mem_wready(mem_wready),
        .mem_bvalid(mem_bvalid), .mem_bready(mem_bready),
        .timer_irq(timer_irq), .uart_tx(uart_tx)
    );

    simple_mem u_mem (
        .clk(clk), .rst_n(rst_n),
        .araddr(mem_araddr), .arvalid(mem_arvalid), .arready(mem_arready),
        .rdata(mem_rdata), .rvalid(mem_rvalid), .rready(mem_rready),
        .awaddr(mem_awaddr), .awvalid(mem_awvalid), .awready(mem_awready),
        .wdata(mem_wdata), .wvalid(mem_wvalid), .wready(mem_wready),
        .bvalid(mem_bvalid), .bready(mem_bready)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;
        timer_irq = 0;

        // Load test program at address 0: addi x1, x0, 5; addi x2, x1, 3
        u_mem.mem[0] = 8'h93; // addi x1, x0, 5
        u_mem.mem[1] = 8'h00;
        u_mem.mem[2] = 8'h50;
        u_mem.mem[3] = 8'h00;
        u_mem.mem[4] = 8'h13; // addi x2, x1, 3
        u_mem.mem[5] = 8'h01;
        u_mem.mem[6] = 8'h30;
        u_mem.mem[7] = 8'h00;

        repeat(2) @(posedge clk);
        rst_n = 1;
        repeat(20) @(posedge clk);
        $finish;
    end

endmodule
