module tb_coremark_merge;
    localparam int MEM_SIZE = 2 * 1024 * 1024;
    localparam [63:0] UART_BASE   = 64'h0000_0000_6000_0000;
    localparam [63:0] TIMER_BASE  = 64'h0000_0000_6004_0000;
    localparam [31:0] INST_EBREAK = 32'h00100073;
    logic clk=0,rst_n; always #5 clk=~clk;
    logic [63:0] imem_araddr,dmem_araddr,dmem_awaddr; logic [127:0] imem_rdata,dmem_rdata,dmem_wdata; logic imem_arvalid,imem_arready,imem_rvalid,imem_rready,dmem_arvalid,dmem_arready,dmem_rvalid,dmem_rready,dmem_awvalid,dmem_awready,dmem_wvalid,dmem_wready,dmem_bvalid,dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1]; integer i,cycle=0; logic [31:0] timer_cycles=0,timer_insts=0; logic mem_touch=0;
    function automatic [7:0] read_byte(input [63:0] addr); begin if(addr<MEM_SIZE) read_byte=mem[addr[20:0]]; else if(addr>=TIMER_BASE && addr<(TIMER_BASE+16)) begin case(addr-TIMER_BASE) 0:read_byte=timer_cycles[7:0];1:read_byte=timer_cycles[15:8];2:read_byte=timer_cycles[23:16];3:read_byte=timer_cycles[31:24];4:read_byte=timer_insts[7:0];5:read_byte=timer_insts[15:8];6:read_byte=timer_insts[23:16];7:read_byte=timer_insts[31:24]; default: read_byte=0; endcase end else if(addr==(UART_BASE+8)) read_byte=0; else read_byte=0; end endfunction
    task automatic wb(input [63:0] a,input [7:0] d); begin if(a<MEM_SIZE) mem[a[20:0]]=d; end endtask
    task automatic handle_store(input [63:0] addr,input [63:0] data,input [2:0] funct3); begin case(funct3) 3'b000: wb(addr,data[7:0]); 3'b001: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); end 3'b010: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); end default: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); wb(addr+4,data[39:32]); wb(addr+5,data[47:40]); wb(addr+6,data[55:48]); wb(addr+7,data[63:56]); end endcase end endtask
    initial begin for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex",mem); end
    assign imem_arready=1; assign imem_rvalid=imem_arvalid;
    always @(imem_araddr) imem_rdata={read_byte(imem_araddr+15),read_byte(imem_araddr+14),read_byte(imem_araddr+13),read_byte(imem_araddr+12),read_byte(imem_araddr+11),read_byte(imem_araddr+10),read_byte(imem_araddr+9),read_byte(imem_araddr+8),read_byte(imem_araddr+7),read_byte(imem_araddr+6),read_byte(imem_araddr+5),read_byte(imem_araddr+4),read_byte(imem_araddr+3),read_byte(imem_araddr+2),read_byte(imem_araddr+1),read_byte(imem_araddr)};
    assign dmem_arready=1; assign dmem_rvalid=dmem_arvalid;
    always @(dmem_araddr or mem_touch or timer_cycles or timer_insts) dmem_rdata={read_byte(dmem_araddr+15),read_byte(dmem_araddr+14),read_byte(dmem_araddr+13),read_byte(dmem_araddr+12),read_byte(dmem_araddr+11),read_byte(dmem_araddr+10),read_byte(dmem_araddr+9),read_byte(dmem_araddr+8),read_byte(dmem_araddr+7),read_byte(dmem_araddr+6),read_byte(dmem_araddr+5),read_byte(dmem_araddr+4),read_byte(dmem_araddr+3),read_byte(dmem_araddr+2),read_byte(dmem_araddr+1),read_byte(dmem_araddr)};
    assign dmem_awready=1; assign dmem_wready=1; assign dmem_bvalid=dmem_awvalid&&dmem_wvalid;
    function automatic bit interesting; input [31:0] x; begin interesting=(x>=32'h000033c8 && x<=32'h00003470); end endfunction
    always @(posedge clk) if(rst_n) begin
      cycle<=cycle+1; timer_cycles<=timer_cycles+1; if(cpu.mem_wb_valid_0) timer_insts<=timer_insts+1; if(cpu.mem_wb_valid_1) timer_insts<=timer_insts+1;
      if(dmem_awvalid&&dmem_wvalid) begin if(cpu.u_lsu.addr_reg==UART_BASE || cpu.u_lsu.addr_reg==(UART_BASE+4)) begin $write("%c", cpu.u_lsu.wdata_reg[7:0]); end else if(cpu.u_lsu.addr_reg!=(TIMER_BASE+8)) begin handle_store(cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.u_lsu.funct3_reg); mem_touch<=~mem_touch; end end
      if(interesting(cpu.pc[31:0])||interesting(cpu.if_id_pc[31:0])||interesting(cpu.id_is_pc[31:0])||interesting(cpu.is_ex_pc[31:0])||cpu.mem_wb_valid_0&&cpu.mem_wb_rd_0==1) begin
        $display("cyc=%0d pc=%08h if=%08h id=%08h ex=%08h flush=%b stall=%b replay=%b memstall=%b | if0=%08h if1=%08h | id0=%08h id1=%08h | ex_v=%b ex_j=%b ex_jalr=%b rs1=%h rs2=%h imm=%h tgt=%h | wb0 rd=%0d res=%h memr=%b | ra=%h a0=%h s1=%h s2=%h s3=%h s4=%h s6=%h s7=%h s8=%h",
          cycle,cpu.pc[31:0],cpu.if_id_pc[31:0],cpu.id_is_pc[31:0],cpu.is_ex_pc[31:0],cpu.flush,cpu.stall,cpu.stall_for_replay,cpu.stall_for_mem,cpu.if_id_inst_0,cpu.if_id_inst_1,cpu.id_is_inst_0,cpu.id_is_inst_1,cpu.is_ex_valid_0,cpu.is_ex_jump_0,cpu.is_ex_jalr_0,cpu.is_ex_rs1_data_0,cpu.is_ex_rs2_data_0,cpu.is_ex_imm_0,cpu.ex_branch_target,cpu.mem_wb_rd_0,cpu.mem_wb_result_0,cpu.mem_wb_mem_read_0,cpu.u_regfile.regs[1],cpu.u_regfile.regs[10],cpu.u_regfile.regs[9],cpu.u_regfile.regs[18],cpu.u_regfile.regs[19],cpu.u_regfile.regs[20],cpu.u_regfile.regs[22],cpu.u_regfile.regs[23],cpu.u_regfile.regs[24]);
      end
      if((cpu.if_id_valid&&(cpu.if_id_inst_0==INST_EBREAK||cpu.if_id_inst_1==INST_EBREAK))||(cpu.id_is_valid&&(cpu.id_is_inst_0==INST_EBREAK||cpu.id_is_inst_1==INST_EBREAK))) begin
        $display("EBREAK seen cycle=%0d pc=%08h a0=%h ra=%h",cycle,cpu.pc[31:0],cpu.u_regfile.regs[10],cpu.u_regfile.regs[1]);
        $finish;
      end
      if(cycle==80000) begin $display("TIMEOUT pc=%08h",cpu.pc[31:0]); $finish; end
    end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
