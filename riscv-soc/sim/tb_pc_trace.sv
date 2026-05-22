module tb_pc_trace;
    localparam int MEM_SIZE = 2*1024*1024;
    logic clk=0,rst_n; always #5 clk=~clk;
    logic [63:0] imem_araddr,dmem_araddr,dmem_awaddr; logic [127:0] imem_rdata,dmem_rdata,dmem_wdata; logic imem_arvalid,imem_arready,imem_rvalid,imem_rready,dmem_arvalid,dmem_arready,dmem_rvalid,dmem_rready,dmem_awvalid,dmem_awready,dmem_wvalid,dmem_wready,dmem_bvalid,dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1]; integer i; function automatic [7:0] rb(input [63:0] a); begin rb=(a<MEM_SIZE)?mem[a[20:0]]:8'h0; end endfunction
    initial begin for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex",mem); end
    assign imem_arready=1; assign imem_rvalid=imem_arvalid; assign imem_rdata={rb(imem_araddr+15),rb(imem_araddr+14),rb(imem_araddr+13),rb(imem_araddr+12),rb(imem_araddr+11),rb(imem_araddr+10),rb(imem_araddr+9),rb(imem_araddr+8),rb(imem_araddr+7),rb(imem_araddr+6),rb(imem_araddr+5),rb(imem_araddr+4),rb(imem_araddr+3),rb(imem_araddr+2),rb(imem_araddr+1),rb(imem_araddr)};
    assign dmem_arready=1; assign dmem_rvalid=dmem_arvalid; assign dmem_rdata={rb(dmem_araddr+15),rb(dmem_araddr+14),rb(dmem_araddr+13),rb(dmem_araddr+12),rb(dmem_araddr+11),rb(dmem_araddr+10),rb(dmem_araddr+9),rb(dmem_araddr+8),rb(dmem_araddr+7),rb(dmem_araddr+6),rb(dmem_araddr+5),rb(dmem_araddr+4),rb(dmem_araddr+3),rb(dmem_araddr+2),rb(dmem_araddr+1),rb(dmem_araddr)}; assign dmem_awready=1; assign dmem_wready=1; assign dmem_bvalid=dmem_awvalid&&dmem_wvalid;
    integer cyc=0; always @(posedge clk) if(rst_n) begin $display("%0d pc=%h if=%h id=%h ex=%h stall=%0d memstall=%0d replay=%0d flush=%0d",cyc,cpu.pc[31:0],cpu.if_id_pc[31:0],cpu.id_is_pc[31:0],cpu.is_ex_pc[31:0],cpu.stall,cpu.stall_for_mem,cpu.stall_for_replay,cpu.flush); cyc<=cyc+1; if(cyc==450) $finish; end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
