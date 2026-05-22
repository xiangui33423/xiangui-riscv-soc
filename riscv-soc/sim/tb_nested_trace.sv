module tb_nested_trace;
    localparam int MEM_SIZE = 65536;
    logic clk=0,rst_n; always #5 clk=~clk;
    logic [63:0] imem_araddr,dmem_araddr,dmem_awaddr;
    logic [127:0] imem_rdata,dmem_rdata,dmem_wdata;
    logic imem_arvalid,imem_arready,imem_rvalid,imem_rready;
    logic dmem_arvalid,dmem_arready,dmem_rvalid,dmem_rready;
    logic dmem_awvalid,dmem_awready,dmem_wvalid,dmem_wready,dmem_bvalid,dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1]; integer i; integer cyc=0; integer uart_count=0;
    function automatic [7:0] rb(input [63:0] a); begin rb=(a<MEM_SIZE)?mem[a[15:0]]:8'h0; end endfunction
    task automatic wb(input [63:0] a,input [7:0] d); begin if(a<MEM_SIZE) mem[a[15:0]]=d; end endtask
    task automatic store(input [63:0] addr,input [63:0] data,input [2:0] funct3); begin case(funct3) 3'b000: wb(addr,data[7:0]); 3'b001: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); end 3'b010: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); end default: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); wb(addr+4,data[39:32]); wb(addr+5,data[47:40]); wb(addr+6,data[55:48]); wb(addr+7,data[63:56]); end endcase end endtask
    initial begin for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/nested_call.hex",mem); end
    assign imem_arready=1'b1; assign imem_rvalid=imem_arvalid; assign imem_rdata={rb(imem_araddr+15),rb(imem_araddr+14),rb(imem_araddr+13),rb(imem_araddr+12),rb(imem_araddr+11),rb(imem_araddr+10),rb(imem_araddr+9),rb(imem_araddr+8),rb(imem_araddr+7),rb(imem_araddr+6),rb(imem_araddr+5),rb(imem_araddr+4),rb(imem_araddr+3),rb(imem_araddr+2),rb(imem_araddr+1),rb(imem_araddr)};
    assign dmem_arready=1'b1; assign dmem_rvalid=dmem_arvalid; assign dmem_rdata={rb(dmem_araddr+15),rb(dmem_araddr+14),rb(dmem_araddr+13),rb(dmem_araddr+12),rb(dmem_araddr+11),rb(dmem_araddr+10),rb(dmem_araddr+9),rb(dmem_araddr+8),rb(dmem_araddr+7),rb(dmem_araddr+6),rb(dmem_araddr+5),rb(dmem_araddr+4),rb(dmem_araddr+3),rb(dmem_araddr+2),rb(dmem_araddr+1),rb(dmem_araddr)}; assign dmem_awready=1'b1; assign dmem_wready=1'b1; assign dmem_bvalid=dmem_awvalid&&dmem_wvalid;

    always @(posedge clk) if(rst_n) begin
        cyc <= cyc + 1;
        if(dmem_awvalid&&dmem_wvalid) begin
            $display("STORE cyc=%0d addr=%h data=%h funct3=%b state=%0d ready=%b",cyc,cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.u_lsu.funct3_reg,cpu.u_lsu.state,cpu.mem_ready);
            if(cpu.u_lsu.addr_reg==64'h6000_0000) begin
                $write("UART:%c\n", cpu.u_lsu.wdata_reg[7:0]);
                uart_count<=uart_count+1;
            end else store(cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.u_lsu.funct3_reg);
        end
        $display("cyc=%0d pc=%h if_pc=%h id_pc=%h ex_pc=%h flush=%b stall=%b memstall=%b replay=%b | if0=%h if1=%h | id0=%h id1=%h | ex_rd0=%0d ex_jump0=%b ex_jalr0=%b ex_memr0=%b ex_memw0=%b ex_rs1=%h ex_rs2=%h ex_imm=%h ex_tgt=%h | exmem_rd0=%0d exmem_memr=%b exmem_memw=%b exmem_alu=%h exmem_rs2=%h | memwb_rd0=%0d memwb_res=%h memwb_wr=%b memwb_memr=%b | ra=%h sp=%h a0=%h",
            cyc,cpu.pc[31:0],cpu.if_id_pc[31:0],cpu.id_is_pc[31:0],cpu.is_ex_pc[31:0],cpu.flush,cpu.stall,cpu.stall_for_mem,cpu.stall_for_replay,
            cpu.if_id_inst_0,cpu.if_id_inst_1,cpu.id_is_inst_0,cpu.id_is_inst_1,
            cpu.is_ex_rd_0,cpu.is_ex_jump_0,cpu.is_ex_jalr_0,cpu.is_ex_mem_read_0,cpu.is_ex_mem_write_0,cpu.is_ex_rs1_data_0,cpu.is_ex_rs2_data_0,cpu.is_ex_imm_0,cpu.ex_branch_target,
            cpu.ex_mem_rd_0,cpu.ex_mem_mem_read_0,cpu.ex_mem_mem_write_0,cpu.ex_mem_alu_result_0,cpu.ex_mem_rs2_data_0,
            cpu.mem_wb_rd_0,cpu.mem_wb_result_0,cpu.mem_wb_reg_write_0,cpu.mem_wb_mem_read_0,
            cpu.u_regfile.regs[1],cpu.u_regfile.regs[2],cpu.u_regfile.regs[10]);
        if(cyc==80) begin
            $display("FINAL uart=%0d ra=%h sp=%h mem[fff8..ffff]=%02x %02x %02x %02x %02x %02x %02x %02x",uart_count,cpu.u_regfile.regs[1],cpu.u_regfile.regs[2],mem['hfff8],mem['hfff9],mem['hfffa],mem['hfffb],mem['hfffc],mem['hfffd],mem['hfffe],mem['hffff]);
            $finish;
        end
    end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
