module tb_loadstore;
    logic clk = 0, rst_n;
    always #5 clk = ~clk;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;
    rv64_superscalar_6stage cpu(.*);

    logic [7:0] imem [0:1023];
    logic [7:0] dmem [0:1023];

    initial begin
        // addi x1,x0,100 (base address)
        imem[0]=8'h93; imem[1]=8'h00; imem[2]=8'h40; imem[3]=8'h06;
        // addi x2,x0,42 (value to store)
        imem[4]=8'h13; imem[5]=8'h01; imem[6]=8'ha0; imem[7]=8'h02;
        // nop
        imem[8]=8'h13; imem[9]=8'h00; imem[10]=8'h00; imem[11]=8'h00;
        // nop
        imem[12]=8'h13; imem[13]=8'h00; imem[14]=8'h00; imem[15]=8'h00;
        // nop
        imem[16]=8'h13; imem[17]=8'h00; imem[18]=8'h00; imem[19]=8'h00;
        // sd x2,0(x1) (store x2 to mem[x1])
        imem[20]=8'h23; imem[21]=8'hb0; imem[22]=8'h20; imem[23]=8'h00;
        // nop
        imem[24]=8'h13; imem[25]=8'h00; imem[26]=8'h00; imem[27]=8'h00;
        // nop
        imem[28]=8'h13; imem[29]=8'h00; imem[30]=8'h00; imem[31]=8'h00;
        // ld x3,0(x1) (load from mem[x1] to x3)
        imem[32]=8'h83; imem[33]=8'hb1; imem[34]=8'h00; imem[35]=8'h00;
    end

    assign imem_arready = 1;
    assign imem_rdata = {imem[imem_araddr[9:0]+15], imem[imem_araddr[9:0]+14], imem[imem_araddr[9:0]+13], imem[imem_araddr[9:0]+12],
                        imem[imem_araddr[9:0]+11], imem[imem_araddr[9:0]+10], imem[imem_araddr[9:0]+9], imem[imem_araddr[9:0]+8],
                        imem[imem_araddr[9:0]+7], imem[imem_araddr[9:0]+6], imem[imem_araddr[9:0]+5], imem[imem_araddr[9:0]+4],
                        imem[imem_araddr[9:0]+3], imem[imem_araddr[9:0]+2], imem[imem_araddr[9:0]+1], imem[imem_araddr[9:0]]};
    assign imem_rvalid = imem_arvalid;

    // Data memory
    assign dmem_arready = 1;
    assign dmem_rdata = {dmem[dmem_araddr[9:0]+15], dmem[dmem_araddr[9:0]+14], dmem[dmem_araddr[9:0]+13], dmem[dmem_araddr[9:0]+12],
                        dmem[dmem_araddr[9:0]+11], dmem[dmem_araddr[9:0]+10], dmem[dmem_araddr[9:0]+9], dmem[dmem_araddr[9:0]+8],
                        dmem[dmem_araddr[9:0]+7], dmem[dmem_araddr[9:0]+6], dmem[dmem_araddr[9:0]+5], dmem[dmem_araddr[9:0]+4],
                        dmem[dmem_araddr[9:0]+3], dmem[dmem_araddr[9:0]+2], dmem[dmem_araddr[9:0]+1], dmem[dmem_araddr[9:0]]};
    assign dmem_rvalid = dmem_arvalid;
    assign dmem_awready = 1;
    assign dmem_wready = 1;
    assign dmem_bvalid = dmem_wvalid;

    always @(posedge clk) begin
        if (dmem_wvalid && dmem_wready) begin
            {dmem[dmem_awaddr[9:0]+15], dmem[dmem_awaddr[9:0]+14], dmem[dmem_awaddr[9:0]+13], dmem[dmem_awaddr[9:0]+12],
             dmem[dmem_awaddr[9:0]+11], dmem[dmem_awaddr[9:0]+10], dmem[dmem_awaddr[9:0]+9], dmem[dmem_awaddr[9:0]+8],
             dmem[dmem_awaddr[9:0]+7], dmem[dmem_awaddr[9:0]+6], dmem[dmem_awaddr[9:0]+5], dmem[dmem_awaddr[9:0]+4],
             dmem[dmem_awaddr[9:0]+3], dmem[dmem_awaddr[9:0]+2], dmem[dmem_awaddr[9:0]+1], dmem[dmem_awaddr[9:0]]} <= dmem_wdata;
            $display("STORE addr=%h data=%h", dmem_awaddr, dmem_wdata);
        end
        if (dmem_arvalid) begin
            $display("LOAD addr=%h data=%h", dmem_araddr, dmem_rdata);
        end
    end

    integer cycle = 0;
    always @(posedge clk) if (rst_n) begin
        cycle <= cycle + 1;
        if (cycle >= 11 && cycle <= 15) begin
            $display("T%0d: addr_reg=%h byte_offset=%0d rdata=%h",
                cycle, cpu.u_lsu.addr_reg, cpu.u_lsu.byte_offset, cpu.mem_rdata_out);
        end
        if (cycle == 20) begin
            $display("Final: x1=%0d x2=%0d x3=%0d", cpu.u_regfile.regs[1], cpu.u_regfile.regs[2], cpu.u_regfile.regs[3]);
            if (cpu.u_regfile.regs[1]==100 && cpu.u_regfile.regs[2]==42 && cpu.u_regfile.regs[3]==42)
                $display("LOAD/STORE TEST PASSED!");
            else
                $display("TEST FAILED!");
            $finish;
        end
    end
    initial begin rst_n = 0; repeat(2) @(posedge clk); rst_n = 1; end
endmodule
