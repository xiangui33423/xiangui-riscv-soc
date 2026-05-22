module tb_coremark_stackslot;
    localparam int MEM_SIZE = 2 * 1024 * 1024;
    localparam [63:0] UART_BASE   = 64'h0000_0000_6000_0000;
    localparam [63:0] TIMER_BASE  = 64'h0000_0000_6004_0000;
    logic clk=0,rst_n; always #5 clk=~clk;
    logic [63:0] imem_araddr,dmem_araddr,dmem_awaddr; logic [127:0] imem_rdata,dmem_rdata,dmem_wdata; logic imem_arvalid,imem_arready,imem_rvalid,imem_rready,dmem_arvalid,dmem_arready,dmem_rvalid,dmem_rready,dmem_awvalid,dmem_awready,dmem_wvalid,dmem_wready,dmem_bvalid,dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1]; integer i,cycle=0; logic [31:0] timer_cycles=0,timer_insts=0; logic mem_touch=0;
    function automatic [7:0] read_byte(input [63:0] addr); begin if(addr<MEM_SIZE) read_byte=mem[addr[20:0]]; else if (addr>=TIMER_BASE && addr<(TIMER_BASE+16)) begin case(addr-TIMER_BASE) 0:read_byte=timer_cycles[7:0];1:read_byte=timer_cycles[15:8];2:read_byte=timer_cycles[23:16];3:read_byte=timer_cycles[31:24];4:read_byte=timer_insts[7:0];5:read_byte=timer_insts[15:8];6:read_byte=timer_insts[23:16];7:read_byte=timer_insts[31:24]; default: read_byte=0; endcase end else read_byte=0; end endfunction
    task automatic wb(input [63:0] a,input [7:0] d); begin if(a<MEM_SIZE) mem[a[20:0]]=d; end endtask
    task automatic handle_store(input [63:0] addr,input [63:0] data,input [2:0] funct3); begin case(funct3) 3'b000: wb(addr,data[7:0]); 3'b001: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); end 3'b010: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); end default: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); wb(addr+4,data[39:32]); wb(addr+5,data[47:40]); wb(addr+6,data[55:48]); wb(addr+7,data[63:56]); end endcase end endtask
    initial begin for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex",mem); end
    assign imem_arready=1; assign imem_rvalid=imem_arvalid; assign imem_rdata={read_byte(imem_araddr+15),read_byte(imem_araddr+14),read_byte(imem_araddr+13),read_byte(imem_araddr+12),read_byte(imem_araddr+11),read_byte(imem_araddr+10),read_byte(imem_araddr+9),read_byte(imem_araddr+8),read_byte(imem_araddr+7),read_byte(imem_araddr+6),read_byte(imem_araddr+5),read_byte(imem_araddr+4),read_byte(imem_araddr+3),read_byte(imem_araddr+2),read_byte(imem_araddr+1),read_byte(imem_araddr)};
    assign dmem_arready=1; assign dmem_rvalid=dmem_arvalid; assign dmem_rdata=({read_byte(dmem_araddr+15),read_byte(dmem_araddr+14),read_byte(dmem_araddr+13),read_byte(dmem_araddr+12),read_byte(dmem_araddr+11),read_byte(dmem_araddr+10),read_byte(dmem_araddr+9),read_byte(dmem_araddr+8),read_byte(dmem_araddr+7),read_byte(dmem_araddr+6),read_byte(dmem_araddr+5),read_byte(dmem_araddr+4),read_byte(dmem_araddr+3),read_byte(dmem_araddr+2),read_byte(dmem_araddr+1),read_byte(dmem_araddr)}) ^ {4{timer_cycles,timer_insts}} ^ {4{timer_cycles,timer_insts}} ^ {128{mem_touch}} ^ {128{mem_touch}}; assign dmem_awready=1; assign dmem_wready=1; assign dmem_bvalid=dmem_awvalid&&dmem_wvalid;
    always @(posedge clk) if(rst_n) begin
      cycle<=cycle+1; timer_cycles<=timer_cycles+1; if(cpu.mem_wb_valid_0) timer_insts<=timer_insts+1; if(cpu.mem_wb_valid_1) timer_insts<=timer_insts+1;
      if(dmem_awvalid&&dmem_wvalid && cpu.u_lsu.addr_reg!=UART_BASE && cpu.u_lsu.addr_reg!=(UART_BASE+4) && cpu.u_lsu.addr_reg!=(TIMER_BASE+8)) begin
        handle_store(cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.u_lsu.funct3_reg); mem_touch<=~mem_touch;
        if(cpu.u_lsu.addr_reg>=64'hffed0 && cpu.u_lsu.addr_reg<64'hffee0) $display("STORE cyc=%0d pc=%08h addr=%h data=%h rs2=%h bytes[%h]=%02x %02x %02x %02x %02x %02x %02x %02x",cycle,cpu.ex_mem_pc[31:0],cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.ex_mem_rs2_data_0,cpu.u_lsu.addr_reg,mem[cpu.u_lsu.addr_reg+7],mem[cpu.u_lsu.addr_reg+6],mem[cpu.u_lsu.addr_reg+5],mem[cpu.u_lsu.addr_reg+4],mem[cpu.u_lsu.addr_reg+3],mem[cpu.u_lsu.addr_reg+2],mem[cpu.u_lsu.addr_reg+1],mem[cpu.u_lsu.addr_reg]);
      end
      if(dmem_arvalid && cpu.dmem_araddr>=64'hffed0 && cpu.dmem_araddr<64'hffee0) begin
        $display("READREQ cyc=%0d pc=%08h araddr=%h dmem_rdata=%h membytes=%02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x",cycle,cpu.ex_mem_pc[31:0],dmem_araddr,dmem_rdata,mem[dmem_araddr+15],mem[dmem_araddr+14],mem[dmem_araddr+13],mem[dmem_araddr+12],mem[dmem_araddr+11],mem[dmem_araddr+10],mem[dmem_araddr+9],mem[dmem_araddr+8],mem[dmem_araddr+7],mem[dmem_araddr+6],mem[dmem_araddr+5],mem[dmem_araddr+4],mem[dmem_araddr+3],mem[dmem_araddr+2],mem[dmem_araddr+1],mem[dmem_araddr]);
      end
      if(cpu.mem_wb_valid_0 && cpu.mem_wb_rd_0==5'd1) $display("WBRA cyc=%0d pc=%08h res=%h memr=%b",cycle,cpu.ex_mem_pc[31:0],cpu.mem_wb_result_0,cpu.mem_wb_mem_read_0);
      if ((cpu.pc[31:0] > 32'h00010000) || (cpu.pc[1:0] != 2'b00)) $finish;
    end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
