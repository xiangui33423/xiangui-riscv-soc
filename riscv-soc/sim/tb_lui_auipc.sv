module tb_lui_auipc;
    logic clk = 0, rst_n;
    always #5 clk = ~clk;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;
    rv64_superscalar_6stage cpu(.*);

    logic [7:0] mem [0:1023];
    initial begin
        // lui x1,0x12345 (load 0x12345000)
        mem[0]=8'hb7; mem[1]=8'h50; mem[2]=8'h34; mem[3]=8'h12;
        // auipc x2,0x1000 (PC + 0x1000000)
        mem[4]=8'h17; mem[5]=8'h01; mem[6]=8'h00; mem[7]=8'h10;
    end

    assign imem_arready = 1;
    assign imem_rdata = {mem[imem_araddr[9:0]+15], mem[imem_araddr[9:0]+14], mem[imem_araddr[9:0]+13], mem[imem_araddr[9:0]+12],
                        mem[imem_araddr[9:0]+11], mem[imem_araddr[9:0]+10], mem[imem_araddr[9:0]+9], mem[imem_araddr[9:0]+8],
                        mem[imem_araddr[9:0]+7], mem[imem_araddr[9:0]+6], mem[imem_araddr[9:0]+5], mem[imem_araddr[9:0]+4],
                        mem[imem_araddr[9:0]+3], mem[imem_araddr[9:0]+2], mem[imem_araddr[9:0]+1], mem[imem_araddr[9:0]]};
    assign imem_rvalid = imem_arvalid;
    assign dmem_arready = 1; assign dmem_rdata = 0; assign dmem_rvalid = dmem_arvalid;
    assign dmem_awready = 1; assign dmem_wready = 1; assign dmem_bvalid = 0;

    initial begin
        rst_n = 0; repeat(2) @(posedge clk); rst_n = 1; repeat(15) @(posedge clk);
        $display("x1=0x%h (expected: 0x12345000)", cpu.u_regfile.regs[1]);
        $display("x2=0x%h (expected: 0x10000004)", cpu.u_regfile.regs[2]);
        if (cpu.u_regfile.regs[1]==64'h12345000 && cpu.u_regfile.regs[2]==64'h10000004)
            $display("LUI/AUIPC TEST PASSED!");
        else
            $display("TEST FAILED!");
        $finish;
    end
endmodule
