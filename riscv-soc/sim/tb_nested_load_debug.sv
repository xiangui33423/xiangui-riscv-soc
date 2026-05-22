module tb_nested_load_debug;
    localparam int MEM_SIZE = 65536;
    logic clk=0,rst_n; always #5 clk=~clk;
    logic [63:0] imem_araddr,dmem_araddr,dmem_awaddr;
    logic [127:0] imem_rdata,dmem_rdata,dmem_wdata;
    logic imem_arvalid,imem_arready,imem_rvalid,imem_rready;
    logic dmem_arvalid,dmem_arready,dmem_rvalid,dmem_rready;
    logic dmem_awvalid,dmem_awready,dmem_wvalid,dmem_wready,dmem_bvalid,dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1]; integer i; integer cyc=0;
    function automatic [7:0] rb(input [63:0] a); begin rb=(a<MEM_SIZE)?mem[a[15:0]]:8'h0; end endfunction
    task automatic wb(input [63:0] a,input [7:0] d); begin if(a<MEM_SIZE) mem[a[15:0]]=d; end endtask
    task automatic store(input [63:0] addr,input [63:0] data,input [2:0] funct3); begin case(funct3) 3'b000: wb(addr,data[7:0]); 3'b001: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); end 3'b010: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); end default: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); wb(addr+4,data[39:32]); wb(addr+5,data[47:40]); wb(addr+6,data[55:48]); wb(addr+7,data[63:56]); end endcase end endtask
    initial begin for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/nested_call.hex",mem); end
    assign imem_arready=1'b1; assign imem_rvalid=imem_arvalid; assign imem_rdata={rb(imem_araddr+15),rb(imem_araddr+14),rb(imem_araddr+13),rb(imem_araddr+12),rb(imem_araddr+11),rb(imem_araddr+10),rb(imem_araddr+9),rb(imem_araddr+8),rb(imem_araddr+7),rb(imem_araddr+6),rb(imem_araddr+5),rb(imem_araddr+4),rb(imem_araddr+3),rb(imem_araddr+2),rb(imem_araddr+1),rb(imem_araddr)};
    assign dmem_arready=1'b1; assign dmem_rvalid=dmem_arvalid; assign dmem_rdata={rb(dmem_araddr+15),rb(dmem_araddr+14),rb(dmem_araddr+13),rb(dmem_araddr+12),rb(dmem_araddr+11),rb(dmem_araddr+10),rb(dmem_araddr+9),rb(dmem_araddr+8),rb(dmem_araddr+7),rb(dmem_araddr+6),rb(dmem_araddr+5),rb(dmem_araddr+4),rb(dmem_araddr+3),rb(dmem_araddr+2),rb(dmem_araddr+1),rb(dmem_araddr)}; assign dmem_awready=1'b1; assign dmem_wready=1'b1; assign dmem_bvalid=dmem_awvalid&&dmem_wvalid;
    always @(posedge clk) if(rst_n) begin
        cyc<=cyc+1;
        if(dmem_awvalid&&dmem_wvalid) begin
            store(cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.u_lsu.funct3_reg);
            $display("STORE cyc=%0d addr=%h data=%h bytes=%02x %02x %02x %02x %02x %02x %02x %02x",cyc,cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,mem['hfff8],mem['hfff9],mem['hfffa],mem['hfffb],mem['hfffc],mem['hfffd],mem['hfffe],mem['hffff]);
        end
        if(cyc>=22 && cyc<=30) begin
            $display("cyc=%0d pc=%h exmem_memr=%b exmem_addr=%h rd=%0d state=%0d ready=%b arvalid=%b araddr=%h rvalid=%b dmem_rdata=%h addr_reg=%h byte_off=%0d rdata_reg=%h mem_rdata_out=%h memwb_rd=%0d memwb_res=%h ra=%h sp=%h membytes=%02x %02x %02x %02x %02x %02x %02x %02x",
                cyc,cpu.pc[31:0],cpu.ex_mem_mem_read_0,cpu.ex_mem_alu_result_0,cpu.ex_mem_rd_0,cpu.u_lsu.state,cpu.mem_ready,dmem_arvalid,dmem_araddr,dmem_rvalid,dmem_rdata,cpu.u_lsu.addr_reg,cpu.u_lsu.byte_offset,cpu.u_lsu.rdata_reg,cpu.mem_rdata_out,cpu.mem_wb_rd_0,cpu.mem_wb_result_0,cpu.u_regfile.regs[1],cpu.u_regfile.regs[2],mem['hfff8],mem['hfff9],mem['hfffa],mem['hfffb],mem['hfffc],mem['hfffd],mem['hfffe],mem['hffff]);
        end
        if(cyc==35) $finish;
    end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
