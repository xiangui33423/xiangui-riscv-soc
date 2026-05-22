module test_cpu;
    logic clk = 0;
    always #5 clk = ~clk;
    
    logic rst_n;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;
    
    rv64_superscalar_6stage cpu(.*);
    
    assign imem_arready = 1;
    assign imem_rdata = 128'h00000013_00500093; // nop, addi x1,x0,5
    assign imem_rvalid = 1;
    
    assign dmem_arready = 1;
    assign dmem_rdata = 0;
    assign dmem_rvalid = 1;
    assign dmem_awready = 1;
    assign dmem_wready = 1;
    assign dmem_bvalid = 0;
    
    initial begin
        rst_n = 0;
        #20 rst_n = 1;
        #200;
        $display("PC=%h x1=%0d", cpu.pc, cpu.u_regfile.regs[1]);
        $finish;
    end
endmodule
