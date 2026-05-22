module tb_jal;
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
        // jal x1,8 (jump to offset 8, save PC+4 to x1)
        mem[0]=8'hef; mem[1]=8'h00; mem[2]=8'h80; mem[3]=8'h00;
        // addi x2,x0,99 (should be skipped)
        mem[4]=8'h13; mem[5]=8'h31; mem[6]=8'h30; mem[7]=8'h06;
        // addi x3,x0,10 (target at offset 8)
        mem[8]=8'h93; mem[9]=8'h01; mem[10]=8'ha0; mem[11]=8'h00;
    end

    assign imem_arready = 1;
    assign imem_rdata = {mem[imem_araddr[9:0]+15], mem[imem_araddr[9:0]+14], mem[imem_araddr[9:0]+13], mem[imem_araddr[9:0]+12],
                        mem[imem_araddr[9:0]+11], mem[imem_araddr[9:0]+10], mem[imem_araddr[9:0]+9], mem[imem_araddr[9:0]+8],
                        mem[imem_araddr[9:0]+7], mem[imem_araddr[9:0]+6], mem[imem_araddr[9:0]+5], mem[imem_araddr[9:0]+4],
                        mem[imem_araddr[9:0]+3], mem[imem_araddr[9:0]+2], mem[imem_araddr[9:0]+1], mem[imem_araddr[9:0]]};
    assign imem_rvalid = imem_arvalid;
    assign dmem_arready = 1; assign dmem_rdata = 0; assign dmem_rvalid = dmem_arvalid;
    assign dmem_awready = 1; assign dmem_wready = 1; assign dmem_bvalid = 0;

    integer cycle = 0;
    always @(posedge clk) if (rst_n) begin
        cycle <= cycle + 1;
        if (cycle <= 10) $display("T%0d: pc=%h x1=%0d x2=%0d x3=%0d", cycle, cpu.pc, cpu.u_regfile.regs[1], cpu.u_regfile.regs[2], cpu.u_regfile.regs[3]);
        if (cycle == 15) begin
            $display("Final: x1=%0d x2=%0d x3=%0d", cpu.u_regfile.regs[1], cpu.u_regfile.regs[2], cpu.u_regfile.regs[3]);
            if (cpu.u_regfile.regs[1]==4 && cpu.u_regfile.regs[2]==0 && cpu.u_regfile.regs[3]==10)
                $display("JAL TEST PASSED!");
            else
                $display("TEST FAILED!");
            $finish;
        end
    end
    initial begin rst_n = 0; repeat(2) @(posedge clk); rst_n = 1; end
endmodule
