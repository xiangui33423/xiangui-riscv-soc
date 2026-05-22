// ============================================================================
// tb_mem_ctrl_top.sv
// ============================================================================
// Description: mem_ctrl_top 集成测试（4 master）
//   - 单 master 基本读写
//   - 多 master 并发读（验证仲裁）
//   - FR-FCFS 行命中优先（同 bank 同行请求优先于跨行请求）
//   - 多 master 并发写 + 读（posted write + 写转读转发）
//   - 写队列满时背压
//   - 不同 master 写同地址后读（最后写者胜）
// ============================================================================

module tb_mem_ctrl_top;

    // ========================================================================
    // 参数（加速仿真）
    // ========================================================================
    localparam int N_MASTERS      = 4;
    localparam int ADDR_WIDTH     = 64;
    localparam int DATA_WIDTH     = 128;
    localparam int STRB_WIDTH     = 16;
    localparam int NUM_BANKS      = 4;
    localparam int ROWS_PER_BANK  = 4;
    localparam int COLS_PER_ROW   = 4;
    localparam int CLK_PERIOD_NS  = 10;
    localparam int T_CL_NS        = 20;
    localparam int T_RCD_NS       = 20;
    localparam int T_RP_NS        = 20;
    localparam int T_RAS_NS       = 40;
    localparam int T_WR_NS        = 20;
    localparam int T_CTRL_NS      = 10;
    localparam int RD_QUEUE_DEPTH = 8;
    localparam int WR_QUEUE_DEPTH = 8;

    localparam int BANK_BITS = $clog2(NUM_BANKS);
    localparam int ROW_BITS  = $clog2(ROWS_PER_BANK);
    localparam int COL_BITS  = $clog2(COLS_PER_ROW);
    localparam int BANK_LSB  = 4;
    localparam int ROW_LSB   = BANK_LSB + BANK_BITS;
    localparam int COL_LSB   = ROW_LSB  + ROW_BITS;

    function automatic logic [ADDR_WIDTH-1:0] make_addr(
        input int bank, row, col
    );
        make_addr = 64'(bank) << BANK_LSB |
                    64'(row)  << ROW_LSB  |
                    64'(col)  << COL_LSB;
    endfunction

    // ========================================================================
    // 信号声明
    // ========================================================================
    logic clk, rst_n;

    logic [ADDR_WIDTH-1:0] s_araddr  [N_MASTERS];
    logic [N_MASTERS-1:0]  s_arvalid;
    logic [N_MASTERS-1:0]  s_arready;
    logic [DATA_WIDTH-1:0] s_rdata   [N_MASTERS];
    logic [N_MASTERS-1:0]  s_rvalid;
    logic [N_MASTERS-1:0]  s_rready;

    logic [ADDR_WIDTH-1:0] s_awaddr  [N_MASTERS];
    logic [N_MASTERS-1:0]  s_awvalid;
    logic [N_MASTERS-1:0]  s_awready;
    logic [DATA_WIDTH-1:0] s_wdata   [N_MASTERS];
    logic [STRB_WIDTH-1:0] s_wstrb   [N_MASTERS];
    logic [N_MASTERS-1:0]  s_wvalid;
    logic [N_MASTERS-1:0]  s_wready;
    logic [N_MASTERS-1:0]  s_bvalid;
    logic [N_MASTERS-1:0]  s_bready;

    int pass_count = 0;
    int fail_count = 0;

    // ========================================================================
    // DUT
    // ========================================================================
    mem_ctrl_top #(
        .N_MASTERS      (N_MASTERS),
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .STRB_WIDTH     (STRB_WIDTH),
        .NUM_BANKS      (NUM_BANKS),
        .ROWS_PER_BANK  (ROWS_PER_BANK),
        .COLS_PER_ROW   (COLS_PER_ROW),
        .CLK_PERIOD_NS  (CLK_PERIOD_NS),
        .T_CL_NS        (T_CL_NS),
        .T_RCD_NS       (T_RCD_NS),
        .T_RP_NS        (T_RP_NS),
        .T_RAS_NS       (T_RAS_NS),
        .T_WR_NS        (T_WR_NS),
        .T_CTRL_NS      (T_CTRL_NS),
        .RD_QUEUE_DEPTH (RD_QUEUE_DEPTH),
        .WR_QUEUE_DEPTH (WR_QUEUE_DEPTH)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .s_araddr  (s_araddr),
        .s_arvalid (s_arvalid),
        .s_arready (s_arready),
        .s_rdata   (s_rdata),
        .s_rvalid  (s_rvalid),
        .s_rready  (s_rready),
        .s_awaddr  (s_awaddr),
        .s_awvalid (s_awvalid),
        .s_awready (s_awready),
        .s_wdata   (s_wdata),
        .s_wstrb   (s_wstrb),
        .s_wvalid  (s_wvalid),
        .s_wready  (s_wready),
        .s_bvalid  (s_bvalid),
        .s_bready  (s_bready)
    );

    // ========================================================================
    // 时钟
    // ========================================================================
    initial clk = 0;
    always #5 clk = ~clk;

    // ========================================================================
    // 辅助任务
    // ========================================================================
    task automatic wait_clk(input int n = 1);
        repeat (n) @(posedge clk);
        #1;
    endtask

    // 单 master 写
    task automatic m_write(
        input int                     mid,
        input logic [ADDR_WIDTH-1:0]  addr,
        input logic [DATA_WIDTH-1:0]  data,
        input logic [STRB_WIDTH-1:0]  strb = '1
    );
        s_awaddr[mid]  = addr;
        s_awvalid[mid] = 1'b1;
        @(posedge clk); while (!s_awready[mid]) @(posedge clk); #1;
        s_awvalid[mid] = 1'b0;

        s_wdata[mid]  = data;
        s_wstrb[mid]  = strb;
        s_wvalid[mid] = 1'b1;
        @(posedge clk); while (!s_wready[mid]) @(posedge clk); #1;
        s_wvalid[mid] = 1'b0;

        s_bready[mid] = 1'b1;
        @(posedge clk); while (!s_bvalid[mid]) @(posedge clk); #1;
        s_bready[mid] = 1'b0;
    endtask

    // 单 master 读
    task automatic m_read(
        input  int                    mid,
        input  logic [ADDR_WIDTH-1:0] addr,
        output logic [DATA_WIDTH-1:0] data
    );
        s_araddr[mid]  = addr;
        s_arvalid[mid] = 1'b1;
        @(posedge clk); while (!s_arready[mid]) @(posedge clk); #1;
        s_arvalid[mid] = 1'b0;

        s_rready[mid] = 1'b1;
        @(posedge clk); while (!s_rvalid[mid]) @(posedge clk);
        data = s_rdata[mid]; #1;
        s_rready[mid] = 1'b0;
    endtask

    task automatic check(
        input string  desc,
        input logic [DATA_WIDTH-1:0] got,
        input logic [DATA_WIDTH-1:0] exp
    );
        if (got === exp) begin
            $display("  PASS: %s", desc);
            pass_count++;
        end else begin
            $display("  FAIL: %s  got=%0h  exp=%0h", desc, got, exp);
            fail_count++;
        end
    endtask

    // ========================================================================
    // 测试主体
    // ========================================================================
    logic [DATA_WIDTH-1:0] rdata0, rdata1, rdata2, rdata3;

    initial begin
        // 初始化所有信号
        for (int i = 0; i < N_MASTERS; i++) begin
            s_araddr[i]  = '0; s_arvalid[i] = 1'b0; s_rready[i]  = 1'b0;
            s_awaddr[i]  = '0; s_awvalid[i] = 1'b0;
            s_wdata[i]   = '0; s_wstrb[i]   = '0; s_wvalid[i] = 1'b0;
            s_bready[i]  = 1'b0;
        end

        rst_n = 1'b0;
        wait_clk(3);
        rst_n = 1'b1;
        wait_clk(210);  // 等待 INIT 完成

        $display("=== mem_ctrl_top 集成测试开始 ===");

        // ----------------------------------------------------------------
        // 测试 1：单 master 基本读写
        // ----------------------------------------------------------------
        $display("\n[测试 1] 单 master 基本读写");
        m_write(0, make_addr(0,0,0), 128'hDEAD_BEEF_0000_0001_0000_0002_0000_0003);
        m_read (0, make_addr(0,0,0), rdata0);
        check("master0 写后读", rdata0, 128'hDEAD_BEEF_0000_0001_0000_0002_0000_0003);

        m_write(3, make_addr(3,2,1), 128'hCAFE_BABE_1111_2222_3333_4444_5555_6666);
        m_read (3, make_addr(3,2,1), rdata3);
        check("master3 写后读", rdata3, 128'hCAFE_BABE_1111_2222_3333_4444_5555_6666);

        // ----------------------------------------------------------------
        // 测试 2：多 master 并发写（不同地址）
        // ----------------------------------------------------------------
        $display("\n[测试 2] 多 master 并发写（不同 bank）");
        fork
            m_write(0, make_addr(0,0,0), 128'hAAAA_0000_AAAA_0000_AAAA_0000_AAAA_0000);
            m_write(1, make_addr(1,0,0), 128'hBBBB_1111_BBBB_1111_BBBB_1111_BBBB_1111);
            m_write(2, make_addr(2,0,0), 128'hCCCC_2222_CCCC_2222_CCCC_2222_CCCC_2222);
            m_write(3, make_addr(3,0,0), 128'hDDDD_3333_DDDD_3333_DDDD_3333_DDDD_3333);
        join
        wait_clk(5);

        // 逐一读回验证
        m_read(0, make_addr(0,0,0), rdata0);
        m_read(1, make_addr(1,0,0), rdata1);
        m_read(2, make_addr(2,0,0), rdata2);
        m_read(3, make_addr(3,0,0), rdata3);
        check("并发写 master0 读回", rdata0, 128'hAAAA_0000_AAAA_0000_AAAA_0000_AAAA_0000);
        check("并发写 master1 读回", rdata1, 128'hBBBB_1111_BBBB_1111_BBBB_1111_BBBB_1111);
        check("并发写 master2 读回", rdata2, 128'hCCCC_2222_CCCC_2222_CCCC_2222_CCCC_2222);
        check("并发写 master3 读回", rdata3, 128'hDDDD_3333_DDDD_3333_DDDD_3333_DDDD_3333);

        // ----------------------------------------------------------------
        // 测试 3：多 master 并发读（同 bank 不同列，行命中）
        // ----------------------------------------------------------------
        $display("\n[测试 3] 多 master 并发读（同 bank 行命中）");
        // 先写 bank0 row0 的 4 列
        m_write(0, make_addr(0,0,0), 128'h0000_0000_0000_0000_0000_0000_0000_0001);
        m_write(0, make_addr(0,0,1), 128'h0000_0000_0000_0000_0000_0000_0000_0002);
        m_write(0, make_addr(0,0,2), 128'h0000_0000_0000_0000_0000_0000_0000_0003);
        m_write(0, make_addr(0,0,3), 128'h0000_0000_0000_0000_0000_0000_0000_0004);
        wait_clk(5);

        // 4 个 master 同时读 bank0 row0 的不同列
        fork
            m_read(0, make_addr(0,0,0), rdata0);
            m_read(1, make_addr(0,0,1), rdata1);
            m_read(2, make_addr(0,0,2), rdata2);
            m_read(3, make_addr(0,0,3), rdata3);
        join
        check("并发读 col0", rdata0, 128'h0000_0000_0000_0000_0000_0000_0000_0001);
        check("并发读 col1", rdata1, 128'h0000_0000_0000_0000_0000_0000_0000_0002);
        check("并发读 col2", rdata2, 128'h0000_0000_0000_0000_0000_0000_0000_0003);
        check("并发读 col3", rdata3, 128'h0000_0000_0000_0000_0000_0000_0000_0004);

        // ----------------------------------------------------------------
        // 测试 4：FR-FCFS 行命中优先验证
        //   master0 发行缺失请求（bank0 row1），master1 发行命中请求（bank0 row0）
        //   期望 master1 先完成（行命中优先）
        // ----------------------------------------------------------------
        $display("\n[测试 4] FR-FCFS 行命中优先");
        // 确保 bank0 row0 已打开（上一个测试已打开）
        // master0 请求 bank0 row1（行缺失），master1 请求 bank0 row0（行命中）
        begin
            int t0_done, t1_done;
            t0_done = 0; t1_done = 0;

            fork
                begin
                    // master0：行缺失（bank0 row1）
                    s_araddr[0]  = make_addr(0, 1, 0);
                    s_arvalid[0] = 1'b1;
                    @(posedge clk); while (!s_arready[0]) @(posedge clk); #1;
                    s_arvalid[0] = 1'b0;
                    s_rready[0]  = 1'b1;
                    @(posedge clk); while (!s_rvalid[0]) @(posedge clk);
                    t0_done = $time; #1;
                    s_rready[0] = 1'b0;
                end
                begin
                    // master1：行命中（bank0 row0）—— 稍晚一拍发出
                    wait_clk(2);
                    s_araddr[1]  = make_addr(0, 0, 0);
                    s_arvalid[1] = 1'b1;
                    @(posedge clk); while (!s_arready[1]) @(posedge clk); #1;
                    s_arvalid[1] = 1'b0;
                    s_rready[1]  = 1'b1;
                    @(posedge clk); while (!s_rvalid[1]) @(posedge clk);
                    t1_done = $time; #1;
                    s_rready[1] = 1'b0;
                end
            join

            if (t1_done <= t0_done) begin
                $display("  PASS: FR-FCFS 行命中请求先完成（t_hit=%0t, t_miss=%0t）", t1_done, t0_done);
                pass_count++;
            end else begin
                $display("  FAIL: FR-FCFS 行命中请求未先完成（t_hit=%0t, t_miss=%0t）", t1_done, t0_done);
                fail_count++;
            end
        end

        // ----------------------------------------------------------------
        // 测试 5：不同 master 写同地址，最后写者胜
        // ----------------------------------------------------------------
        $display("\n[测试 5] 不同 master 写同地址（最后写者胜）");
        // 串行写，master1 后写
        m_write(0, make_addr(2,1,0), 128'hAAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA);
        wait_clk(3);
        m_write(1, make_addr(2,1,0), 128'hBBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB);
        wait_clk(20);  // 等待两次写都提交到 BRAM
        m_read(0, make_addr(2,1,0), rdata0);
        check("最后写者胜（master1 覆盖 master0）", rdata0,
              128'hBBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB);

        // ----------------------------------------------------------------
        // 测试 6：写队列满时背压（连续发 WR_QUEUE_DEPTH+1 个写请求）
        // ----------------------------------------------------------------
        $display("\n[测试 6] 写队列满时背压");
        begin
            int accepted;
            accepted = 0;
            // 快速发出多个写请求，检查 awready 是否在队列满时拉低
            for (int i = 0; i < WR_QUEUE_DEPTH + 2; i++) begin
                s_awaddr[0]  = make_addr(0, 0, i % COLS_PER_ROW);
                s_awvalid[0] = 1'b1;
                @(posedge clk);
                if (s_awready[0]) begin
                    accepted++;
                    #1;
                    s_awvalid[0] = 1'b0;
                    s_wdata[0]   = 128'(i);
                    s_wstrb[0]   = '1;
                    s_wvalid[0]  = 1'b1;
                    @(posedge clk iff s_wready[0]); #1;
                    s_wvalid[0]  = 1'b0;
                    s_bready[0]  = 1'b1;
                    @(posedge clk iff s_bvalid[0]); #1;
                    s_bready[0]  = 1'b0;
                end else begin
                    #1;
                    s_awvalid[0] = 1'b0;
                end
            end
            // 只要有至少一次 awready=0（背压），测试通过
            if (accepted <= WR_QUEUE_DEPTH) begin
                $display("  PASS: 写队列满时背压正常（接受 %0d/%0d 个请求）",
                         accepted, WR_QUEUE_DEPTH + 2);
                pass_count++;
            end else begin
                $display("  FAIL: 写队列满时未产生背压（接受 %0d 个请求）", accepted);
                fail_count++;
            end
        end

        // ----------------------------------------------------------------
        // 结果汇总
        // ----------------------------------------------------------------
        wait_clk(10);
        $display("\n=== 测试结果 ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);
        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");
        $finish;
    end

    // 超时保护
    initial begin
        #2000000;
        $display("TIMEOUT: 测试未在规定时间内完成");
        $finish;
    end

endmodule
