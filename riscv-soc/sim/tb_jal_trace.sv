module tb_jal_trace;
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
        mem[0]=8'h6f; mem[1]=8'h00; mem[2]=8'h80; mem[3]=8'h00;
        mem[4]=8'h13; mem[5]=8'h31; mem[6]=8'h30; mem[7]=8'h06;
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
        if (cycle <= 8) begin
            $display("T%0d: EX jump=%b rd=%0d | MEM jump=%b rd=%0d pc=%h | WB rd=%0d res=%h write=%b", 
                     cycle, cpu.is_ex_jump_0, cpu.is_ex_rd_0,
                     cpu.ex_mem_jump_0, cpu.ex_mem_rd_0, cpu.ex_mem_pc,
                     cpu.mem_wb_rd_0, cpu.mem_wb_result_0, cpu.mem_wb_reg_write_0);
            $display("     x1=%0d", cpu.u_regfile.regs[1]);
        end
        if (cycle == 10) begin
            $display("Final: x1=%0d", cpu.u_regfile.regs[1]);
            $finish;
        end
    end
    initial begin rst_n = 0; repeat(2) @(posedge clk); rst_n = 1; end
endmodule
