module tb_store_check;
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
        imem[0]=8'h93; imem[1]=8'h00; imem[2]=8'h40; imem[3]=8'h06;
        imem[4]=8'h13; imem[5]=8'h01; imem[6]=8'ha0; imem[7]=8'h02;
        imem[8]=8'h13; imem[9]=8'h00; imem[10]=8'h00; imem[11]=8'h00;
        imem[12]=8'h13; imem[13]=8'h00; imem[14]=8'h00; imem[15]=8'h00;
        imem[16]=8'h13; imem[17]=8'h00; imem[18]=8'h00; imem[19]=8'h00;
        imem[20]=8'h23; imem[21]=8'hb0; imem[22]=8'h20; imem[23]=8'h00;
    end

    assign imem_arready = 1;
    assign imem_rdata = {imem[imem_araddr[9:0]+15], imem[imem_araddr[9:0]+14], imem[imem_araddr[9:0]+13], imem[imem_araddr[9:0]+12],
                        imem[imem_araddr[9:0]+11], imem[imem_araddr[9:0]+10], imem[imem_araddr[9:0]+9], imem[imem_araddr[9:0]+8],
                        imem[imem_araddr[9:0]+7], imem[imem_araddr[9:0]+6], imem[imem_araddr[9:0]+5], imem[imem_araddr[9:0]+4],
                        imem[imem_araddr[9:0]+3], imem[imem_araddr[9:0]+2], imem[imem_araddr[9:0]+1], imem[imem_araddr[9:0]]};
    assign imem_rvalid = imem_arvalid;

    assign dmem_arready = 1;
    assign dmem_rdata = {dmem[dmem_araddr[9:0]+15], dmem[dmem_araddr[9:0]+14], dmem[dmem_araddr[9:0]+13], dmem[dmem_araddr[9:0]+12],
                        dmem[dmem_araddr[9:0]+11], dmem[dmem_araddr[9:0]+10], dmem[dmem_araddr[9:0]+9], dmem[dmem_araddr[9:0]+8],
                        dmem[dmem_araddr[9:0]+7], dmem[dmem_araddr[9:0]+6], dmem[dmem_araddr[9:0]+5], dmem[dmem_araddr[9:0]+4],
                        dmem[dmem_araddr[9:0]+3], dmem[dmem_araddr[9:0]+2], dmem[dmem_araddr[9:0]+1], dmem[dmem_araddr[9:0]]};
    assign dmem_rvalid = dmem_arvalid;
    assign dmem_awready = 1;
    assign dmem_wready = 1;
    assign dmem_bvalid = dmem_wvalid;

    integer cycle = 0;

    always @(posedge clk) begin
        if (dmem_wvalid && dmem_wready) begin
            {dmem[dmem_awaddr[9:0]+15], dmem[dmem_awaddr[9:0]+14], dmem[dmem_awaddr[9:0]+13], dmem[dmem_awaddr[9:0]+12],
             dmem[dmem_awaddr[9:0]+11], dmem[dmem_awaddr[9:0]+10], dmem[dmem_awaddr[9:0]+9], dmem[dmem_awaddr[9:0]+8],
             dmem[dmem_awaddr[9:0]+7], dmem[dmem_awaddr[9:0]+6], dmem[dmem_awaddr[9:0]+5], dmem[dmem_awaddr[9:0]+4],
             dmem[dmem_awaddr[9:0]+3], dmem[dmem_awaddr[9:0]+2], dmem[dmem_awaddr[9:0]+1], dmem[dmem_awaddr[9:0]]} <= dmem_wdata;
            $display("T%0d: WRITE addr=%h data=%h", cycle, dmem_awaddr, dmem_wdata);
        end
    end
    always @(posedge clk) if (rst_n) begin
        cycle <= cycle + 1;
        if (dmem_awvalid) $display("T%0d: awvalid addr=%h", cycle, dmem_awaddr);
        if (dmem_wvalid) $display("T%0d: wvalid data=%h", cycle, dmem_wdata);
        if (cycle == 12) begin
            $display("Memory at addr 100: %h", {dmem[107], dmem[106], dmem[105], dmem[104], dmem[103], dmem[102], dmem[101], dmem[100]});
            $finish;
        end
    end
    initial begin rst_n = 0; repeat(2) @(posedge clk); rst_n = 1; end
endmodule
