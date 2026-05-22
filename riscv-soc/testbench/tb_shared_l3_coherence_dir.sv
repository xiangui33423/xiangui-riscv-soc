module tb_shared_l3_coherence_dir;

    localparam logic [63:0] COH_ADDR     = 64'h0000_0000_000e_0000;
    localparam logic [63:0] CPU_COH_ADDR = 64'h0000_0000_800e_0000;
    localparam int MEM_BYTES = 2 * 1024 * 1024;
    localparam logic [1:0] DIR_I  = 2'b00;
    localparam logic [1:0] DIR_EA = 2'b01;
    localparam logic [1:0] DIR_EB = 2'b10;
    localparam logic [1:0] DIR_S  = 2'b11;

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

    integer a_inv_count;
    integer b_inv_count;
    integer cycle_count;
    integer progress_step;
    logic [63:0] last_a_inv_addr, last_b_inv_addr;

    function automatic [127:0] mkline(input logic [63:0] lo, input logic [63:0] hi);
        begin
            mkline = {hi, lo};
        end
    endfunction

    task automatic fail(input [1023:0] msg);
        begin
            $display("FAIL: %0s", msg);
            $finish(1);
        end
    endtask

    task automatic check_dir_state(
        input logic [1:0] expected,
        input [1023:0]    msg
    );
        begin
            if (dut.dir_state[dut.coh_dir_idx(COH_ADDR)] !== expected) begin
                $display("Expected dir_state=%0d got=%0d", expected, dut.dir_state[dut.coh_dir_idx(COH_ADDR)]);
                fail(msg);
            end
        end
    endtask

    task automatic a_read_line(
        input  logic [63:0]  addr,
        output logic [127:0] data
    );
        begin
            @(negedge clk);
            a_araddr  = addr;
            a_arvalid = 1'b1;
            a_rready  = 1'b1;

            @(posedge clk);
            @(negedge clk);
            a_arvalid = 1'b0;

            while (a_rvalid !== 1'b1)
                @(negedge clk);
            data = a_rdata;
            @(posedge clk);
            @(negedge clk);
            a_rready = 1'b0;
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

    task automatic b_write_line(
        input logic [63:0]  addr,
        input logic [127:0] data,
        input logic [15:0]  strb
    );
        begin
            @(negedge clk);
            b_awaddr  = addr;
            b_awvalid = 1'b1;
            b_bready  = 1'b1;

            #1;
            while (b_awready !== 1'b1)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            b_awvalid = 1'b0;
            b_wdata   = data;
            b_wstrb   = strb;
            b_wvalid  = 1'b1;

            #1;
            while (b_wready !== 1'b1)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            b_wvalid = 1'b0;

            while (b_bvalid !== 1'b1)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            b_bready = 1'b0;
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

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_inv_count   <= 0;
            b_inv_count   <= 0;
            cycle_count   <= 0;
            progress_step <= 0;
            last_a_inv_addr <= '0;
            last_b_inv_addr <= '0;
        end else begin
            cycle_count <= cycle_count + 1;

            if (a_inv_valid && a_inv_ready) begin
                a_inv_count     <= a_inv_count + 1;
                last_a_inv_addr <= a_inv_addr;
            end

            if (b_inv_valid && b_inv_ready) begin
                b_inv_count     <= b_inv_count + 1;
                last_b_inv_addr <= b_inv_addr;
            end
        end
    end

    initial begin
        wait (rst_n === 1'b1);
        repeat (2001) @(posedge clk);
        $display("TIMEOUT: progress_step=%0d a_awready=%0b a_wready=%0b a_bvalid=%0b a_rvalid=%0b b_awready=%0b b_wready=%0b b_bvalid=%0b b_rvalid=%0b arb_state=%0d",
            progress_step, a_awready, a_wready, a_bvalid, a_rvalid, b_awready, b_wready, b_bvalid, b_rvalid, dut.arb_state);
        fail("shared L3 directory test timed out");
    end

    initial begin
        logic [127:0] rd_data;
        logic [127:0] line1;
        logic [127:0] line2;
        logic [127:0] line3;
        logic [127:0] line4;

        a_araddr = '0;
        a_arvalid = 1'b0;
        a_rready = 1'b0;
        a_awaddr = '0;
        a_awvalid = 1'b0;
        a_wdata = '0;
        a_wstrb = '0;
        a_wvalid = 1'b0;
        a_bready = 1'b0;

        b_araddr = '0;
        b_arvalid = 1'b0;
        b_rready = 1'b0;
        b_awaddr = '0;
        b_awvalid = 1'b0;
        b_wdata = '0;
        b_wstrb = '0;
        b_wvalid = 1'b0;
        b_bready = 1'b0;

        a_inv_ready = 1'b1;
        b_inv_ready = 1'b1;

        line1 = mkline(64'h0000_0000_0000_0001, 64'ha1a1_a1a1_a1a1_a1a1);
        line2 = mkline(64'h0000_0000_0000_0002, 64'ha2a2_a2a2_a2a2_a2a2);
        line3 = mkline(64'h0000_0000_0000_0003, 64'ha3a3_a3a3_a3a3_a3a3);
        line4 = mkline(64'h0000_0000_0000_0004, 64'hb4b4_b4b4_b4b4_b4b4);

        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        progress_step = 1;
        a_read_line(COH_ADDR, rd_data);
        if (rd_data !== 128'h0)
            fail("initial coherent read should return zero line");
        check_dir_state(DIR_EA, "first coherent read should establish A-exclusive directory state");
        if ((a_inv_count != 0) || (b_inv_count != 0))
            fail("initial coherent read should not emit peer invalidation");

        progress_step = 2;
        a_write_line(COH_ADDR, line1, 16'hffff);
        check_dir_state(DIR_EA, "writer-exclusive line should remain in A-exclusive state");
        if ((a_inv_count != 0) || (b_inv_count != 0))
            fail("writer-exclusive line should not invalidate peer");

        progress_step = 3;
        b_read_line(COH_ADDR, rd_data);
        if (rd_data !== line1)
            fail("peer coherent read did not observe first write");
        check_dir_state(DIR_S, "peer read of A-exclusive line should promote directory state to shared");
        if ((a_inv_count != 0) || (b_inv_count != 0))
            fail("shared read should not emit invalidation");

        progress_step = 4;
        a_write_line(COH_ADDR, line2, 16'hffff);
        check_dir_state(DIR_EA, "A write to shared line should regain A-exclusive state");
        if (b_inv_count != 1 || last_b_inv_addr != CPU_COH_ADDR)
            fail("peer-shared line write from A should invalidate B exactly once");

        progress_step = 5;
        a_write_line(COH_ADDR, line3, 16'hffff);
        check_dir_state(DIR_EA, "follow-up A write should keep A-exclusive state");
        if (b_inv_count != 1)
            fail("exclusive writer follow-up store should not re-invalidate peer");

        progress_step = 6;
        b_read_line(COH_ADDR, rd_data);
        if (rd_data !== line3)
            fail("peer reread did not observe latest writer-exclusive line");
        check_dir_state(DIR_S, "peer reread of A-exclusive line should return to shared state");

        progress_step = 7;
        b_write_line(COH_ADDR, line4, 16'hffff);
        check_dir_state(DIR_EB, "B write to shared line should transfer exclusivity to B");
        if (a_inv_count != 1 || last_a_inv_addr != CPU_COH_ADDR)
            fail("peer-shared line write from B should invalidate A exactly once");

        progress_step = 8;
        a_read_line(COH_ADDR, rd_data);
        if (rd_data !== line4)
            fail("final coherent read did not observe peer write");
        check_dir_state(DIR_S, "final peer read should leave directory in shared state");

        if ((a_inv_count != 1) || (b_inv_count != 1))
            fail("directory should suppress redundant invalidations");

        $display("PASS: shared L3 explicit directory state machine suppresses redundant peer invalidations");
        $display("a_inv_count=%0d b_inv_count=%0d final_state=%0d final_lo=0x%016h",
            a_inv_count, b_inv_count, dut.dir_state[dut.coh_dir_idx(COH_ADDR)], rd_data[63:0]);
        $finish;
    end

endmodule
