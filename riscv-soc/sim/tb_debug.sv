module tb_debug;
    logic clk = 0, rst_n;
    always #5 clk = ~clk;

    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;

    rv64_superscalar_6stage cpu(.*);

    assign imem_arready = 1;
    assign imem_rdata = 128'h00000013_00500093;
    assign imem_rvalid = imem_arvalid;

    assign dmem_arready = 1;
    assign dmem_rdata = 0;
    assign dmem_rvalid = dmem_arvalid;
    assign dmem_awready = 1;
    assign dmem_wready = 1;
    assign dmem_bvalid = 0;

    integer cycle = 0;
    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;
            if (cycle < 8) begin
                $display("T%0d: PC=%h inst0=%h", cycle, cpu.pc, cpu.inst_0);
                $display("  ID: rd0=%0d rs1_0=%0d rs2_0=%0d imm0=%h alu_op0=%h",
                         cpu.id_rd_0, cpu.id_rs1_0, cpu.id_rs2_0, cpu.id_imm_0, cpu.id_alu_op_0);
                $display("  IS: rs1_data0=%h rs2_data0=%h imm0=%h",
                         cpu.is_rs1_data_0, cpu.is_rs2_data_0, cpu.id_is_imm_0);
                $display("  EX: alu_in_a=%h alu_in_b=%h alu_res=%h",
                         cpu.is_ex_rs1_data_0, cpu.is_ex_imm_0, cpu.ex_alu_result_0);
                $display("  WB: rd=%0d data=%h x1=%0d", cpu.mem_wb_rd_0, cpu.mem_wb_result_0, cpu.u_regfile.regs[1]);
            end
            if (cycle >= 10) $finish;
        end
    end

    initial begin
        rst_n = 0;
        repeat(2) @(posedge clk);
        rst_n = 1;
    end
endmodule
