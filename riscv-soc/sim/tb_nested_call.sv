module tb_nested_call;
    localparam int MEM_SIZE = 65536;
    localparam [31:0] INST_EBREAK = 32'h00100073;
    logic clk=0,rst_n; always #5 clk=~clk;
    logic [63:0] imem_araddr,dmem_araddr,dmem_awaddr;
    logic [127:0] imem_rdata,dmem_rdata,dmem_wdata;
    logic imem_arvalid,imem_arready,imem_rvalid,imem_rready;
    logic dmem_arvalid,dmem_arready,dmem_rvalid,dmem_rready;
    logic dmem_awvalid,dmem_awready,dmem_wvalid,dmem_wready,dmem_bvalid,dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1]; integer i; integer cyc=0; integer uart_count=0;
    logic seen_ebreak = 1'b0;
    integer drain_cycles = 0;
    task automatic wb(input [63:0] a,input [7:0] d); begin if(a<MEM_SIZE) mem[a[15:0]]=d; end endtask
    task automatic store(input [63:0] addr,input [63:0] data,input [2:0] funct3); begin case(funct3) 3'b000: wb(addr,data[7:0]); 3'b001: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); end 3'b010: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); end default: begin wb(addr,data[7:0]); wb(addr+1,data[15:8]); wb(addr+2,data[23:16]); wb(addr+3,data[31:24]); wb(addr+4,data[39:32]); wb(addr+5,data[47:40]); wb(addr+6,data[55:48]); wb(addr+7,data[63:56]); end endcase end endtask
    initial begin for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0; $readmemh("software/nested_call.hex",mem); end
    assign imem_arready=1'b1; assign imem_rvalid=imem_arvalid;
    always_comb begin
        imem_rdata = 128'h0;
        for (int byte_idx = 0; byte_idx < 16; byte_idx++) begin
            if ((imem_araddr + byte_idx) < MEM_SIZE)
                imem_rdata[byte_idx*8 +: 8] = mem[imem_araddr + byte_idx];
        end
    end
    assign dmem_arready=1'b1; assign dmem_rvalid=dmem_arvalid;
    always_comb begin
        dmem_rdata = 128'h0;
        for (int byte_idx = 0; byte_idx < 16; byte_idx++) begin
            if ((dmem_araddr + byte_idx) < MEM_SIZE)
                dmem_rdata[byte_idx*8 +: 8] = mem[dmem_araddr + byte_idx];
        end
    end
    assign dmem_awready=1'b1; assign dmem_wready=1'b1; assign dmem_bvalid=dmem_awvalid&&dmem_wvalid;
    always @(posedge clk) if(rst_n) begin
        cyc<=cyc+1;
        if(dmem_awvalid&&dmem_wvalid) begin
            if(cpu.u_lsu.addr_reg==64'h6000_0000) begin
                $write("%c", cpu.u_lsu.wdata_reg[7:0]);
                uart_count<=uart_count+1;
            end else store(cpu.u_lsu.addr_reg,cpu.u_lsu.wdata_reg,cpu.u_lsu.funct3_reg);
        end
        if(!seen_ebreak &&
           ((cpu.if_id_valid&&(cpu.if_id_inst_0==INST_EBREAK||cpu.if_id_inst_1==INST_EBREAK))||
            (cpu.id_is_valid&&(cpu.id_is_inst_0==INST_EBREAK||cpu.id_is_inst_1==INST_EBREAK)))) begin
            seen_ebreak <= 1'b1;
            drain_cycles <= 20;
        end
        if(seen_ebreak && drain_cycles > 0) drain_cycles <= drain_cycles - 1;
        if(seen_ebreak && drain_cycles == 1) begin
            $display("\nFINAL cyc=%0d pc=%h ra=%h sp=%h uart_count=%0d",cyc,cpu.pc[31:0],cpu.u_regfile.regs[1],cpu.u_regfile.regs[2],uart_count);
            $display("mem[fff8..ffff]=%02x %02x %02x %02x %02x %02x %02x %02x", mem['hfff8],mem['hfff9],mem['hfffa],mem['hfffb],mem['hfffc],mem['hfffd],mem['hfffe],mem['hffff]);
            if (uart_count == 1) $display("PASS: nested call returned correctly");
            else $display("FAIL: nested call did not reach UART write");
            $finish;
        end
        if(cyc==200) begin $display("TIMEOUT pc=%h ra=%h sp=%h uart=%0d",cpu.pc[31:0],cpu.u_regfile.regs[1],cpu.u_regfile.regs[2],uart_count); $finish; end
    end
    initial begin rst_n=0; repeat(2) @(posedge clk); rst_n=1; end
endmodule
