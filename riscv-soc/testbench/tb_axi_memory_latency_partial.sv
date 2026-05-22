module tb_axi_memory_latency_partial;
    localparam int ADDR_WIDTH = 32;
    localparam int MEM_SIZE   = 8192; // 32-bit words

    logic                  clk = 1'b0;
    logic                  rst_n = 1'b0;
    logic [ADDR_WIDTH-1:0] axi_araddr;
    logic [2:0]            axi_arprot;
    logic                  axi_arvalid;
    logic                  axi_arready;
    logic [127:0]          axi_rdata;
    logic [1:0]            axi_rresp;
    logic                  axi_rvalid;
    logic                  axi_rready;
    logic [ADDR_WIDTH-1:0] axi_awaddr;
    logic [2:0]            axi_awprot;
    logic                  axi_awvalid;
    logic                  axi_awready;
    logic [127:0]          axi_wdata;
    logic [15:0]           axi_wstrb;
    logic                  axi_wvalid;
    logic                  axi_wready;
    logic [1:0]            axi_bresp;
    logic                  axi_bvalid;
    logic                  axi_bready;

    always #5 clk = ~clk;

    axi_memory_latency #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .MEM_SIZE(MEM_SIZE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr(axi_araddr),
        .axi_arprot(axi_arprot),
        .axi_arvalid(axi_arvalid),
        .axi_arready(axi_arready),
        .axi_rdata(axi_rdata),
        .axi_rresp(axi_rresp),
        .axi_rvalid(axi_rvalid),
        .axi_rready(axi_rready),
        .axi_awaddr(axi_awaddr),
        .axi_awprot(axi_awprot),
        .axi_awvalid(axi_awvalid),
        .axi_awready(axi_awready),
        .axi_wdata(axi_wdata),
        .axi_wstrb(axi_wstrb),
        .axi_wvalid(axi_wvalid),
        .axi_wready(axi_wready),
        .axi_bresp(axi_bresp),
        .axi_bvalid(axi_bvalid),
        .axi_bready(axi_bready)
    );

    task automatic do_write(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [127:0]          data,
        input logic [15:0]           strb
    );
        begin
            axi_awaddr  <= addr;
            axi_awvalid <= 1'b1;
            do @(posedge clk); while (!axi_awready);
            axi_awvalid <= 1'b0;

            axi_wdata   <= data;
            axi_wstrb   <= strb;
            axi_wvalid  <= 1'b1;
            do @(posedge clk); while (!axi_wready);
            axi_wvalid  <= 1'b0;

            axi_bready  <= 1'b1;
            do @(posedge clk); while (!axi_bvalid);
            @(posedge clk);
            axi_bready  <= 1'b0;
        end
    endtask

    task automatic do_read(
        input  logic [ADDR_WIDTH-1:0] addr,
        output logic [127:0]          data
    );
        begin
            axi_araddr  <= addr;
            axi_arvalid <= 1'b1;
            do @(posedge clk); while (!axi_arready);
            axi_arvalid <= 1'b0;

            axi_rready  <= 1'b1;
            do @(posedge clk); while (!axi_rvalid);
            data = axi_rdata;
            @(posedge clk);
            axi_rready  <= 1'b0;
        end
    endtask

    function automatic [63:0] mem64(input int word_index);
        begin
            mem64 = {dut.mem[word_index + 1], dut.mem[word_index]};
        end
    endfunction

    logic [127:0] rd_line;
    int base_word;

    initial begin
        axi_araddr  = '0;
        axi_arprot  = '0;
        axi_arvalid = 1'b0;
        axi_rready  = 1'b0;
        axi_awaddr  = '0;
        axi_awprot  = '0;
        axi_awvalid = 1'b0;
        axi_wdata   = '0;
        axi_wstrb   = '0;
        axi_wvalid  = 1'b0;
        axi_bready  = 1'b0;

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // Mimic the Linux early_pmd write pattern on an aligned 16B line:
        // zero low/high halves, then install low/high 64-bit entries.
        do_write(32'h0000_1000, 128'h0, 16'h00ff);
        do_write(32'h0000_1000, 128'h0, 16'hff00);
        do_write(32'h0000_1000, 128'h0000_0000_0000_0000_0000_0000_2008_00ef, 16'h00ff);
        do_write(32'h0000_1000, 128'h0000_0000_2010_00ef_0000_0000_0000_0000, 16'hff00);

        repeat (40) @(posedge clk);
        do_read(32'h0000_1000, rd_line);

        base_word = (32'h0000_1000 >> 2);
        $display("READ line      = 0x%032h", rd_line);
        $display("MEM low64      = 0x%016h", mem64(base_word));
        $display("MEM high64     = 0x%016h", mem64(base_word + 2));

        if (mem64(base_word) !== 64'h0000_0000_2008_00ef) begin
            $display("FAIL: low64 mismatch");
            $finish_and_return(1);
        end
        if (mem64(base_word + 2) !== 64'h0000_0000_2010_00ef) begin
            $display("FAIL: high64 mismatch");
            $finish_and_return(1);
        end
        if (rd_line !== 128'h0000_0000_2010_00ef_0000_0000_2008_00ef) begin
            $display("FAIL: readback line mismatch");
            $finish_and_return(1);
        end

        $display("PASS: aligned partial writes preserved both halves");
        $finish;
    end
endmodule
