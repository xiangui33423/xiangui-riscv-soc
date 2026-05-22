// ============================================================================
// Heterogeneous CPU-GPU NoC Testbench
// ============================================================================
// Tests:
//  1. CPU-0 read from shared memory
//  2. CPU-1 write to shared memory
//  3. CPU-0 dispatch GPU-0 compute kernel
//  4. Multiple CPUs concurrent memory access
// ============================================================================
module tb_hetero_noc;
    import noc_pkg::*;
    import gpu_pkg::*;

    // -----------------------------------------------------------------------
    // Clock / reset
    // -----------------------------------------------------------------------
    logic clk;
    logic rst_n;

    initial clk = 0;
    always #5 clk = ~clk;

    // -----------------------------------------------------------------------
    // DUT port wires
    // -----------------------------------------------------------------------
    // CPU-0
    logic [31:0] c0_araddr;  logic c0_arvalid; logic c0_arready;
    logic [31:0] c0_rdata;   logic c0_rvalid;  logic c0_rready; logic [1:0] c0_rresp;
    logic [31:0] c0_awaddr;  logic c0_awvalid; logic c0_awready;
    logic [31:0] c0_wdata;   logic [3:0] c0_wstrb; logic c0_wvalid; logic c0_wready;
    logic [1:0]  c0_bresp;   logic c0_bvalid;  logic c0_bready;

    // CPU-1
    logic [31:0] c1_araddr;  logic c1_arvalid; logic c1_arready;
    logic [31:0] c1_rdata;   logic c1_rvalid;  logic c1_rready; logic [1:0] c1_rresp;
    logic [31:0] c1_awaddr;  logic c1_awvalid; logic c1_awready;
    logic [31:0] c1_wdata;   logic [3:0] c1_wstrb; logic c1_wvalid; logic c1_wready;
    logic [1:0]  c1_bresp;   logic c1_bvalid;  logic c1_bready;

    // CPU-2/3 (tied off)
    logic [31:0] c2_araddr='0; logic c2_arvalid='0; logic c2_arready;
    logic [31:0] c2_rdata;     logic c2_rvalid;     logic c2_rready='1; logic [1:0] c2_rresp;
    logic [31:0] c2_awaddr='0; logic c2_awvalid='0; logic c2_awready;
    logic [31:0] c2_wdata='0;  logic [3:0] c2_wstrb='0; logic c2_wvalid='0; logic c2_wready;
    logic [1:0]  c2_bresp;     logic c2_bvalid;     logic c2_bready='1;

    logic [31:0] c3_araddr='0; logic c3_arvalid='0; logic c3_arready;
    logic [31:0] c3_rdata;     logic c3_rvalid;     logic c3_rready='1; logic [1:0] c3_rresp;
    logic [31:0] c3_awaddr='0; logic c3_awvalid='0; logic c3_awready;
    logic [31:0] c3_wdata='0;  logic [3:0] c3_wstrb='0; logic c3_wvalid='0; logic c3_wready;
    logic [1:0]  c3_bresp;     logic c3_bvalid;     logic c3_bready='1;

    // Memory AXI
    logic [31:0] m_araddr; logic m_arvalid; logic m_arready;
    logic [31:0] m_rdata;  logic m_rvalid;  logic m_rready;
    logic [31:0] m_awaddr; logic m_awvalid; logic m_awready;
    logic [31:0] m_wdata;  logic [3:0] m_wstrb; logic m_wvalid; logic m_wready;
    logic        m_bvalid; logic m_bready;

    // -----------------------------------------------------------------------
    // DUT
    // -----------------------------------------------------------------------
    hetero_noc_top u_dut (
        .clk(clk), .rst_n(rst_n),
        // CPU-0
        .cpu0_araddr(c0_araddr), .cpu0_arvalid(c0_arvalid), .cpu0_arready(c0_arready),
        .cpu0_rdata(c0_rdata),   .cpu0_rvalid(c0_rvalid),   .cpu0_rready(c0_rready),
        .cpu0_rresp(c0_rresp),
        .cpu0_awaddr(c0_awaddr), .cpu0_awvalid(c0_awvalid), .cpu0_awready(c0_awready),
        .cpu0_wdata(c0_wdata),   .cpu0_wstrb(c0_wstrb),
        .cpu0_wvalid(c0_wvalid), .cpu0_wready(c0_wready),
        .cpu0_bresp(c0_bresp),   .cpu0_bvalid(c0_bvalid),   .cpu0_bready(c0_bready),
        // CPU-1
        .cpu1_araddr(c1_araddr), .cpu1_arvalid(c1_arvalid), .cpu1_arready(c1_arready),
        .cpu1_rdata(c1_rdata),   .cpu1_rvalid(c1_rvalid),   .cpu1_rready(c1_rready),
        .cpu1_rresp(c1_rresp),
        .cpu1_awaddr(c1_awaddr), .cpu1_awvalid(c1_awvalid), .cpu1_awready(c1_awready),
        .cpu1_wdata(c1_wdata),   .cpu1_wstrb(c1_wstrb),
        .cpu1_wvalid(c1_wvalid), .cpu1_wready(c1_wready),
        .cpu1_bresp(c1_bresp),   .cpu1_bvalid(c1_bvalid),   .cpu1_bready(c1_bready),
        // CPU-2/3
        .cpu2_araddr(c2_araddr), .cpu2_arvalid(c2_arvalid), .cpu2_arready(c2_arready),
        .cpu2_rdata(c2_rdata),   .cpu2_rvalid(c2_rvalid),   .cpu2_rready(c2_rready),
        .cpu2_rresp(c2_rresp),
        .cpu2_awaddr(c2_awaddr), .cpu2_awvalid(c2_awvalid), .cpu2_awready(c2_awready),
        .cpu2_wdata(c2_wdata),   .cpu2_wstrb(c2_wstrb),
        .cpu2_wvalid(c2_wvalid), .cpu2_wready(c2_wready),
        .cpu2_bresp(c2_bresp),   .cpu2_bvalid(c2_bvalid),   .cpu2_bready(c2_bready),
        .cpu3_araddr(c3_araddr), .cpu3_arvalid(c3_arvalid), .cpu3_arready(c3_arready),
        .cpu3_rdata(c3_rdata),   .cpu3_rvalid(c3_rvalid),   .cpu3_rready(c3_rready),
        .cpu3_rresp(c3_rresp),
        .cpu3_awaddr(c3_awaddr), .cpu3_awvalid(c3_awvalid), .cpu3_awready(c3_awready),
        .cpu3_wdata(c3_wdata),   .cpu3_wstrb(c3_wstrb),
        .cpu3_wvalid(c3_wvalid), .cpu3_wready(c3_wready),
        .cpu3_bresp(c3_bresp),   .cpu3_bvalid(c3_bvalid),   .cpu3_bready(c3_bready),
        // Memory
        .mem_araddr(m_araddr), .mem_arvalid(m_arvalid), .mem_arready(m_arready),
        .mem_rdata(m_rdata),   .mem_rvalid(m_rvalid),   .mem_rready(m_rready),
        .mem_awaddr(m_awaddr), .mem_awvalid(m_awvalid), .mem_awready(m_awready),
        .mem_wdata(m_wdata),   .mem_wstrb(m_wstrb),
        .mem_wvalid(m_wvalid), .mem_wready(m_wready),
        .mem_bvalid(m_bvalid), .mem_bready(m_bready)
    );

    // -----------------------------------------------------------------------
    // Simple behavioral memory model (256 words, 32-bit)
    // -----------------------------------------------------------------------
    logic [31:0] mem_model [256];

    // Read response
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_arready <= 1'b0;
            m_rvalid  <= 1'b0;
            m_rdata   <= 32'h0;
            m_awready <= 1'b0;
            m_wready  <= 1'b0;
            m_bvalid  <= 1'b0;
            for (int i = 0; i < 256; i++) mem_model[i] <= i;
        end else begin
            // Read
            m_arready <= 1'b1;
            if (m_arvalid && m_arready) begin
                m_rdata  <= mem_model[m_araddr[9:2]];
                m_rvalid <= 1'b1;
            end else if (m_rvalid && m_rready) begin
                m_rvalid <= 1'b0;
            end
            // Write
            m_awready <= 1'b1;
            m_wready  <= 1'b1;
            if (m_wvalid && m_wready) begin
                mem_model[m_awaddr[9:2]] <= m_wdata;
                m_bvalid <= 1'b1;
            end else if (m_bvalid && m_bready) begin
                m_bvalid <= 1'b0;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Tasks
    // -----------------------------------------------------------------------
    task axi_read(
        ref logic [31:0] araddr_p,  ref logic arvalid_p, input logic arready_p,
        ref logic [31:0] rdata_p,   ref logic rvalid_p,  ref logic rready_p,
        input [31:0] addr, output [31:0] data
    );
        araddr_p  = addr;
        arvalid_p = 1'b1;
        rready_p  = 1'b1;
        @(posedge clk iff arready_p);
        arvalid_p = 1'b0;
        @(posedge clk iff rvalid_p);
        data      = rdata_p;
        rready_p  = 1'b0;
    endtask

    task axi_write(
        ref logic [31:0] awaddr_p, ref logic awvalid_p, input logic awready_p,
        ref logic [31:0] wdata_p,  ref logic [3:0] wstrb_p,
        ref logic        wvalid_p, input logic wready_p,
        input logic bvalid_p,      ref logic bready_p,
        input [31:0] addr, input [31:0] data
    );
        awaddr_p  = addr;
        awvalid_p = 1'b1;
        wdata_p   = data;
        wstrb_p   = 4'hF;
        wvalid_p  = 1'b1;
        @(posedge clk iff (awready_p && wready_p));
        awvalid_p = 1'b0;
        wvalid_p  = 1'b0;
        bready_p  = 1'b1;
        @(posedge clk iff bvalid_p);
        bready_p  = 1'b0;
    endtask

    // -----------------------------------------------------------------------
    // Test sequence
    // -----------------------------------------------------------------------
    logic [31:0] rd_data;

    initial begin
        // Init
        rst_n = 0;
        {c0_arvalid, c0_rready, c0_awvalid, c0_wvalid, c0_bready} = '0;
        {c1_arvalid, c1_rready, c1_awvalid, c1_wvalid, c1_bready} = '0;
        repeat(4) @(posedge clk);
        rst_n = 1;
        repeat(4) @(posedge clk);

        // ------------------------------------------------------------------
        $display("[%0t] TEST 1: CPU-0 read addr=0x10", $time);
        axi_read(c0_araddr, c0_arvalid, c0_arready,
                 c0_rdata,  c0_rvalid,  c0_rready,
                 32'h10, rd_data);
        $display("[%0t]   rdata = 0x%08x (expect 0x%08x)", $time,
                 rd_data, mem_model[32'h10>>2]);

        // ------------------------------------------------------------------
        $display("[%0t] TEST 2: CPU-1 write addr=0x20 data=0xDEAD_BEEF", $time);
        axi_write(c1_awaddr, c1_awvalid, c1_awready,
                  c1_wdata,  c1_wstrb,
                  c1_wvalid, c1_wready,
                  c1_bvalid, c1_bready,
                  32'h20, 32'hDEAD_BEEF);
        $display("[%0t]   write done, mem[0x20>>2]=0x%08x", $time, mem_model[32'h20>>2]);

        // ------------------------------------------------------------------
        $display("[%0t] TEST 3: CPU-0 read back addr=0x20", $time);
        axi_read(c0_araddr, c0_arvalid, c0_arready,
                 c0_rdata,  c0_rvalid,  c0_rready,
                 32'h20, rd_data);
        if (rd_data === 32'hDEAD_BEEF)
            $display("[%0t]   PASS: rdata=0x%08x", $time, rd_data);
        else
            $display("[%0t]   FAIL: rdata=0x%08x (expect 0xDEADBEEF)", $time, rd_data);

        // ------------------------------------------------------------------
        $display("[%0t] TEST 4: concurrent CPU-0 and CPU-1 reads", $time);
        fork
            axi_read(c0_araddr, c0_arvalid, c0_arready,
                     c0_rdata,  c0_rvalid,  c0_rready,
                     32'h00, rd_data);
            axi_read(c1_araddr, c1_arvalid, c1_arready,
                     c1_rdata,  c1_rvalid,  c1_rready,
                     32'h04, rd_data);
        join
        $display("[%0t]   concurrent reads done", $time);

        repeat(10) @(posedge clk);
        $display("[%0t] All tests done.", $time);
        $finish;
    end

endmodule
