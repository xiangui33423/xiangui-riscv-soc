module tb_shared_l3_coherent_writeback;

    localparam logic [63:0] COH_ADDR = 64'h0000_0000_000e_0000;
    localparam logic [63:0] CONFLICT_STRIDE = 64'h0000_0000_0000_4000;
    localparam int MEM_BYTES = 2 * 1024 * 1024;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    logic [63:0]  a_araddr, a_awaddr, b_araddr, b_awaddr;
    logic         a_arvalid, a_arready, a_rvalid, a_rready;
    logic         a_awvalid, a_awready, a_wvalid, a_wready, a_bvalid, a_bready;
    logic [127:0] a_rdata, a_wdata;
    logic [15:0]  a_wstrb;
    logic         b_arvalid, b_arready, b_rvalid, b_rready;
    logic         b_awvalid, b_awready, b_wvalid, b_wready, b_bvalid, b_bready;
    logic [127:0] b_rdata, b_wdata;
    logic [15:0]  b_wstrb;

    logic         a_inv_valid, b_inv_valid;
    logic [63:0]  a_inv_addr, b_inv_addr;
    logic         a_inv_ready, b_inv_ready;

    logic [63:0]  mem_araddr, mem_awaddr;
    logic         mem_arvalid, mem_arready, mem_rvalid, mem_rready;
    logic         mem_awvalid, mem_awready, mem_wvalid, mem_wready, mem_bvalid, mem_bready;
    logic [127:0] mem_rdata, mem_wdata;
    logic [15:0]  mem_wstrb;

    function automatic [127:0] mkline(input logic [63:0] lo, input logic [63:0] hi);
        begin
            mkline = {hi, lo};
        end
    endfunction

    function automatic [127:0] mem_load_line(input logic [63:0] addr);
        logic [63:0] base;
        begin
            base = {addr[63:4], 4'b0};
            mem_load_line = {
                u_mem.mem[base + 15], u_mem.mem[base + 14], u_mem.mem[base + 13], u_mem.mem[base + 12],
                u_mem.mem[base + 11], u_mem.mem[base + 10], u_mem.mem[base +  9], u_mem.mem[base +  8],
                u_mem.mem[base +  7], u_mem.mem[base +  6], u_mem.mem[base +  5], u_mem.mem[base +  4],
                u_mem.mem[base +  3], u_mem.mem[base +  2], u_mem.mem[base +  1], u_mem.mem[base +  0]
            };
        end
    endfunction

    function automatic logic l3_has_line(input logic [63:0] addr);
        logic [9:0]  line_index;
        logic [49:0] line_tag;
        integer      way;
        begin
            line_index = addr[13:4];
            line_tag   = addr[63:14];
            l3_has_line = 1'b0;
            for (way = 0; way < 8; way = way + 1) begin
                if (dut.u_shared_l3.valid_array[way][line_index] &&
                    (dut.u_shared_l3.tag_array[way][line_index] == line_tag))
                    l3_has_line = 1'b1;
            end
        end
    endfunction

    function automatic [127:0] l3_load_line(input logic [63:0] addr);
        logic [9:0]  line_index;
        logic [49:0] line_tag;
        integer      way;
        begin
            line_index = addr[13:4];
            line_tag   = addr[63:14];
            l3_load_line = '0;
            for (way = 0; way < 8; way = way + 1) begin
                if (dut.u_shared_l3.valid_array[way][line_index] &&
                    (dut.u_shared_l3.tag_array[way][line_index] == line_tag))
                    l3_load_line = dut.u_shared_l3.data_array[way][line_index];
            end
        end
    endfunction

    task automatic fail(input [1023:0] msg);
        begin
            $display("FAIL: %0s", msg);
            $finish(1);
        end
    endtask

    task automatic a_write_line(
        input logic [63:0]  addr,
        input logic [127:0] data,
        input logic [15:0]  strb
    );
        begin
            @(negedge clk);
            a_awaddr  = addr;
            a_awvalid = 1'b1;
            a_bready  = 1'b1;

            #1;
            while (a_awready !== 1'b1)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            a_awvalid = 1'b0;
            a_wdata   = data;
            a_wstrb   = strb;
            a_wvalid  = 1'b1;

            #1;
            while (a_wready !== 1'b1)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            a_wvalid = 1'b0;

            while (a_bvalid !== 1'b1)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            a_bready = 1'b0;
        end
    endtask

    task automatic b_read_line(
        input  logic [63:0]  addr,
        output logic [127:0] data
    );
        begin
            @(negedge clk);
            b_araddr  = addr;
            b_arvalid = 1'b1;
            b_rready  = 1'b1;

            @(posedge clk);
            @(negedge clk);
            b_arvalid = 1'b0;

            while (b_rvalid !== 1'b1)
                @(negedge clk);
            data = b_rdata;
            @(posedge clk);
            @(negedge clk);
            b_rready = 1'b0;
        end
    endtask

    shared_l3_cache_dualport #(
        .CACHE_SIZE(131072),
        .WAYS(8),
        .LINE_SIZE(16)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .a_araddr(a_araddr),
        .a_arvalid(a_arvalid),
        .a_arready(a_arready),
        .a_rdata(a_rdata),
        .a_rvalid(a_rvalid),
        .a_rready(a_rready),
        .a_awaddr(a_awaddr),
        .a_awvalid(a_awvalid),
        .a_awready(a_awready),
        .a_wdata(a_wdata),
        .a_wstrb(a_wstrb),
        .a_wvalid(a_wvalid),
        .a_wready(a_wready),
        .a_bvalid(a_bvalid),
        .a_bready(a_bready),
        .b_araddr(b_araddr),
        .b_arvalid(b_arvalid),
        .b_arready(b_arready),
        .b_rdata(b_rdata),
        .b_rvalid(b_rvalid),
        .b_rready(b_rready),
        .b_awaddr(b_awaddr),
        .b_awvalid(b_awvalid),
        .b_awready(b_awready),
        .b_wdata(b_wdata),
        .b_wstrb(b_wstrb),
        .b_wvalid(b_wvalid),
        .b_wready(b_wready),
        .b_bvalid(b_bvalid),
        .b_bready(b_bready),
        .a_inv_valid(a_inv_valid),
        .a_inv_addr(a_inv_addr),
        .a_inv_ready(a_inv_ready),
        .b_inv_valid(b_inv_valid),
        .b_inv_addr(b_inv_addr),
        .b_inv_ready(b_inv_ready),
        .mem_araddr(mem_araddr),
        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_rdata(mem_rdata),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_awaddr(mem_awaddr),
        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_bvalid(mem_bvalid),
        .mem_bready(mem_bready)
    );

    axi_shared_mem_dualport #(
        .MEM_BYTES(MEM_BYTES),
        .PROGRAM_HEX("")
    ) u_mem (
        .clk(clk),
        .rst_n(rst_n),
        .a_axi_araddr(mem_araddr),
        .a_axi_arprot(3'b000),
        .a_axi_arvalid(mem_arvalid),
        .a_axi_arready(mem_arready),
        .a_axi_rdata(mem_rdata),
        .a_axi_rresp(),
        .a_axi_rvalid(mem_rvalid),
        .a_axi_rready(mem_rready),
        .a_axi_awaddr(mem_awaddr),
        .a_axi_awprot(3'b000),
        .a_axi_awvalid(mem_awvalid),
        .a_axi_awready(mem_awready),
        .a_axi_wdata(mem_wdata),
        .a_axi_wstrb(mem_wstrb),
        .a_axi_wvalid(mem_wvalid),
        .a_axi_wready(mem_wready),
        .a_axi_bresp(),
        .a_axi_bvalid(mem_bvalid),
        .a_axi_bready(mem_bready),
        .b_axi_araddr(64'h0),
        .b_axi_arprot(3'b000),
        .b_axi_arvalid(1'b0),
        .b_axi_arready(),
        .b_axi_rdata(),
        .b_axi_rresp(),
        .b_axi_rvalid(),
        .b_axi_rready(1'b0),
        .b_axi_awaddr(64'h0),
        .b_axi_awprot(3'b000),
        .b_axi_awvalid(1'b0),
        .b_axi_awready(),
        .b_axi_wdata(128'h0),
        .b_axi_wstrb(16'h0),
        .b_axi_wvalid(1'b0),
        .b_axi_wready(),
        .b_axi_bresp(),
        .b_axi_bvalid(),
        .b_axi_bready(1'b0)
    );

    initial begin
        logic [127:0] owner_line;
        logic [127:0] peer_line;
        logic [127:0] conflict_line;
        logic [127:0] dram_line;
        logic [127:0] debug_l3_line;
        logic [127:0] debug_dram_line;
        logic [63:0]  conflict_addr;
        integer       idx;

        a_araddr  = '0;
        a_arvalid = 1'b0;
        a_rready  = 1'b0;
        a_awaddr  = '0;
        a_awvalid = 1'b0;
        a_wdata   = '0;
        a_wstrb   = '0;
        a_wvalid  = 1'b0;
        a_bready  = 1'b0;

        b_araddr  = '0;
        b_arvalid = 1'b0;
        b_rready  = 1'b0;
        b_awaddr  = '0;
        b_awvalid = 1'b0;
        b_wdata   = '0;
        b_wstrb   = '0;
        b_wvalid  = 1'b0;
        b_bready  = 1'b0;

        a_inv_ready = 1'b1;
        b_inv_ready = 1'b1;

        owner_line = mkline(64'h0123_4567_89ab_cdef, 64'hfedc_ba98_7654_3210);

        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        a_write_line(COH_ADDR, owner_line, 16'hffff);
        if (mem_load_line(COH_ADDR) !== 128'h0)
            fail("coherent write should stay dirty in shared L3, not immediately update DRAM");

        b_read_line(COH_ADDR, peer_line);
        if (peer_line !== owner_line)
            fail("peer coherent read did not observe dirty shared-L3 line");
        if (mem_load_line(COH_ADDR) !== 128'h0)
            fail("peer coherent read must not force DRAM writeback");

        for (idx = 8; idx < 24; idx = idx + 1) begin
            conflict_addr = COH_ADDR + (CONFLICT_STRIDE * idx);
            conflict_line = mkline(64'h1000_0000_0000_0000 + idx, 64'h2000_0000_0000_0000 + idx);
            a_write_line(conflict_addr, conflict_line, 16'hffff);
        end

        if (mem_load_line(COH_ADDR) !== owner_line) begin
            debug_l3_line   = l3_load_line(COH_ADDR);
            debug_dram_line = mem_load_line(COH_ADDR);
            $display("DEBUG: l3_has_line=%0d l3_lo=0x%016h l3_hi=0x%016h dram_lo=0x%016h dram_hi=0x%016h",
                     l3_has_line(COH_ADDR),
                     debug_l3_line[63:0], debug_l3_line[127:64],
                     debug_dram_line[63:0], debug_dram_line[127:64]);
            fail("dirty coherent line was not written back on shared-L3 eviction");
        end

        dram_line = mem_load_line(COH_ADDR);
        $display("PASS: shared L3 coherent line stays dirty until eviction, then writes back");
        $display("dram_lo=0x%016h dram_hi=0x%016h", dram_line[63:0], dram_line[127:64]);
        $finish;
    end

endmodule
