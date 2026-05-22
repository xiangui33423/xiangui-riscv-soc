module tb_call_trace;
    localparam int MEM_SIZE = 2 * 1024 * 1024;
    logic clk = 0, rst_n;
    always #5 clk = ~clk;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1];
    integer i;
    logic [31:0] timer_cycles=0,timer_insts=0;
    function automatic [7:0] read_byte(input [63:0] addr);
        begin if (addr < MEM_SIZE) read_byte = mem[addr[20:0]]; else read_byte = 0; end
    endfunction
    initial begin for (i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex", mem); end
    assign imem_arready=1'b1; assign imem_rvalid=imem_arvalid;
    assign imem_rdata={read_byte(imem_araddr+15),read_byte(imem_araddr+14),read_byte(imem_araddr+13),read_byte(imem_araddr+12),read_byte(imem_araddr+11),read_byte(imem_araddr+10),read_byte(imem_araddr+9),read_byte(imem_araddr+8),read_byte(imem_araddr+7),read_byte(imem_araddr+6),read_byte(imem_araddr+5),read_byte(imem_araddr+4),read_byte(imem_araddr+3),read_byte(imem_araddr+2),read_byte(imem_araddr+1),read_byte(imem_araddr)};
    assign dmem_arready=1'b1; assign dmem_rvalid=dmem_arvalid; assign dmem_rdata={read_byte(dmem_araddr+15),read_byte(dmem_araddr+14),read_byte(dmem_araddr+13),read_byte(dmem_araddr+12),read_byte(dmem_araddr+11),read_byte(dmem_araddr+10),read_byte(dmem_araddr+9),read_byte(dmem_araddr+8),read_byte(dmem_araddr+7),read_byte(dmem_araddr+6),read_byte(dmem_araddr+5),read_byte(dmem_araddr+4),read_byte(dmem_araddr+3),read_byte(dmem_araddr+2),read_byte(dmem_araddr+1),read_byte(dmem_araddr)};
    assign dmem_awready=1'b1; assign dmem_wready=1'b1; assign dmem_bvalid=dmem_awvalid && dmem_wvalid;
    integer cyc=0;
    always @(posedge clk) begin
      if (rst_n) begin
        cyc<=cyc+1; timer_cycles<=timer_cycles+1; if (cpu.mem_wb_valid_0) timer_insts<=timer_insts+1; if (cpu.mem_wb_valid_1) timer_insts<=timer_insts+1;
        if ((cpu.pc[31:0] >= 32'h000042f0 && cpu.pc[31:0] <= 32'h00004310) ||
            (cpu.if_id_pc[31:0] >= 32'h000042f0 && cpu.if_id_pc[31:0] <= 32'h00004310) ||
            (cpu.id_is_pc[31:0] >= 32'h000042f0 && cpu.id_is_pc[31:0] <= 32'h00004310) ||
            (cpu.is_ex_pc[31:0] >= 32'h000042f0 && cpu.is_ex_pc[31:0] <= 32'h00004310) ||
            (cpu.pc[31:0] >= 32'h000039e0 && cpu.pc[31:0] <= 32'h00003a20) ||
            (cpu.if_id_pc[31:0] >= 32'h000039e0 && cpu.if_id_pc[31:0] <= 32'h00003a20) ||
            (cpu.id_is_pc[31:0] >= 32'h000039e0 && cpu.id_is_pc[31:0] <= 32'h00003a20) ||
            (cpu.is_ex_pc[31:0] >= 32'h000039e0 && cpu.is_ex_pc[31:0] <= 32'h00003a20)) begin
          $display("cyc=%0d pc=%08h if_id_pc=%08h if0=%08h if1=%08h id_is_pc=%08h id0=%08h id1=%08h is_ex_pc=%08h ex_jump0=%0d ex_valid0=%0d ex_tgt=%08h flush=%0d stall=%0d replay=%0d memstall=%0d a0=%08h ra=%08h",
            cyc,cpu.pc[31:0],cpu.if_id_pc[31:0],cpu.if_id_inst_0,cpu.if_id_inst_1,cpu.id_is_pc[31:0],cpu.id_is_inst_0,cpu.id_is_inst_1,cpu.is_ex_pc[31:0],cpu.is_ex_jump_0,cpu.is_ex_valid_0,cpu.ex_branch_target[31:0],cpu.flush,cpu.stall,cpu.stall_for_replay,cpu.stall_for_mem,cpu.u_regfile.regs[10][31:0],cpu.u_regfile.regs[1][31:0]);
        end
        if (cyc==120) $finish;
      end
    end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
