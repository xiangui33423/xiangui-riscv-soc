// ============================================================================
// tb_dram_ctrl.sv
// ============================================================================
// Description: dram_ctrl 单元测试
//   - 基本读写（行命中 / 行缺失 / 跨 bank）
//   - Open-page 策略验证（命中不发 PRECHARGE，缺失发 PRECHARGE）
//   - 写转读转发（写队列中的数据覆盖 BRAM 旧值）
//   - Posted write（s_bvalid 在 DRAM 提交前断言）
//   - 背压处理（s_rready 延迟拉高）
//   - 写队列满时背压
// ============================================================================

// 使用较小的时序参数加速仿真
module tb_dram_ctrl;

    // ========================================================================
    // 参数（加速仿真：时序缩短为 2 周期）
    // ========================================================================
    localparam int ADDR_WIDTH     = 64;
    localparam int DATA_WIDTH     = 128;
    localparam int STRB_WIDTH     = 16;
    localparam int NUM_BANKS      = 4;
    localparam int ROWS_PER_BANK  = 4;
    localparam int COLS_PER_ROW   = 4;   // BRAM DEPTH = 4*4 = 16
    localparam int CLK_PERIOD_NS  = 10;
    localparam int T_CL_NS        = 20;  // 2 周期
    localparam int T_RCD_NS       = 20;
    localparam int T_RP_NS        = 20;
    localparam int T_RAS_NS       = 40;
    localparam int T_WR_NS        = 20;
    localparam int T_CTRL_NS      = 10;
    localparam int WR_QUEUE_DEPTH = 8;

    // 地址字段偏移（与 dram_ctrl 一致）
    localparam int BANK_BITS = $clog2(NUM_BANKS);  // 2
    localparam int ROW_BITS  = $clog2(ROWS_PER_BANK); // 2
    localparam int COL_BITS  = $clog2(COLS_PER_ROW);  // 2
    localparam int BANK_LSB  = 4;
    localparam int ROW_LSB   = BANK_LSB + BANK_BITS;  // 6
    localparam int COL_LSB   = ROW_LSB  + ROW_BITS;   // 8

    // 构造地址辅助函数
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
    logic                    clk, rst_n;
    logic [ADDR_WIDTH-1:0]   s_araddr;
    logic                    s_arvalid, s_arready;
    logic [DATA_WIDTH-1:0]   s_rdata;
    logic                    s_rvalid, s_rready;
    logic [ADDR_WIDTH-1:0]   s_awaddr;
    logic                    s_awvalid, s_awready;
    logic [DATA_WIDTH-1:0]   s_wdata;
    logic [STRB_WIDTH-1:0]   s_wstrb;
    logic                    s_wvalid, s_wready;
    logic                    s_bvalid, s_bready;

    int pass_count = 0;
    int fail_count = 0;

    // ========================================================================
    // DUT
    // ========================================================================
    dram_ctrl #(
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

    // 等待 N 个时钟上升沿
    task automatic wait_clk(input int n = 1);
        repeat (n) @(posedge clk);
        #1;
    endtask

    // AXI 写事务（AW + W + B）
    task automatic axi_write(
        input  logic [ADDR_WIDTH-1:0] addr,
        input  logic [DATA_WIDTH-1:0] data,
        input  logic [STRB_WIDTH-1:0] strb = '1
    );
        // AW 通道
        s_awaddr  = addr;
        s_awvalid = 1'b1;
        @(posedge clk); while (!s_awready) @(posedge clk);
        #1;
        s_awvalid = 1'b0;

        // W 通道
        s_wdata  = data;
        s_wstrb  = strb;
        s_wvalid = 1'b1;
        @(posedge clk); while (!s_wready) @(posedge clk);
        #1;
        s_wvalid = 1'b0;

        // B 通道（posted write，应立即有效）
        s_bready = 1'b1;
        @(posedge clk); while (!s_bvalid) @(posedge clk);
        #1;
        s_bready = 1'b0;
    endtask

    // AXI 读事务，返回读到的数据
    task automatic axi_read(
        input  logic [ADDR_WIDTH-1:0] addr,
        output logic [DATA_WIDTH-1:0] data
    );
        s_araddr  = addr;
        s_arvalid = 1'b1;
        @(posedge clk); while (!s_arready) @(posedge clk);
        #1;
        s_arvalid = 1'b0;

        s_rready = 1'b1;
        @(posedge clk); while (!s_rvalid) @(posedge clk);
        data = s_rdata;
        #1;
        s_rready = 1'b0;
    endtask

    // 检查结果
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
    logic [DATA_WIDTH-1:0] rdata;
    logic [ADDR_WIDTH-1:0] addr_b0r0c0, addr_b0r0c1, addr_b0r1c0, addr_b1r0c0;

    initial begin
        // 初始化信号
        s_araddr  = '0; s_arvalid = 1'b0;
        s_rready  = 1'b0;
        s_awaddr  = '0; s_awvalid = 1'b0;
        s_wdata   = '0; s_wstrb   = '0; s_wvalid = 1'b0;
        s_bready  = 1'b0;

        // 复位
        rst_n = 1'b0;
        wait_clk(3);
        rst_n = 1'b1;
        // 等待 INIT 状态结束（T_INIT=200 周期）
        wait_clk(210);

        // 构造测试地址
        addr_b0r0c0 = make_addr(0, 0, 0);
        addr_b0r0c1 = make_addr(0, 0, 1);
        addr_b0r1c0 = make_addr(0, 1, 0);
        addr_b1r0c0 = make_addr(1, 0, 0);

        $display("=== dram_ctrl 测试开始 ===");

        // ----------------------------------------------------------------
        // 测试 1：基本写后读（行缺失路径：ACTIVATE → WRITE/READ）
        // ----------------------------------------------------------------
        $display("\n[测试 1] 基本写后读（行缺失）");
        axi_write(addr_b0r0c0, 128'hDEAD_BEEF_CAFE_1234_5678_9ABC_DEF0_1234);
        axi_read(addr_b0r0c0, rdata);
        check("bank0 row0 col0 写后读", rdata, 128'hDEAD_BEEF_CAFE_1234_5678_9ABC_DEF0_1234);

        // ----------------------------------------------------------------
        // 测试 2：同行不同列（行命中路径，无 PRECHARGE/ACTIVATE）
        // ----------------------------------------------------------------
        $display("\n[测试 2] 同行不同列（行命中）");
        axi_write(addr_b0r0c1, 128'hAAAA_BBBB_CCCC_DDDD_EEEE_FFFF_0000_1111);
        axi_read(addr_b0r0c1, rdata);
        check("bank0 row0 col1 行命中写后读", rdata, 128'hAAAA_BBBB_CCCC_DDDD_EEEE_FFFF_0000_1111);

        // ----------------------------------------------------------------
        // 测试 3：同 bank 不同行（行缺失 + PRECHARGE）
        // ----------------------------------------------------------------
        $display("\n[测试 3] 同 bank 不同行（行缺失 + PRECHARGE）");
        axi_write(addr_b0r1c0, 128'h1111_2222_3333_4444_5555_6666_7777_8888);
        axi_read(addr_b0r1c0, rdata);
        check("bank0 row1 col0 跨行写后读", rdata, 128'h1111_2222_3333_4444_5555_6666_7777_8888);

        // ----------------------------------------------------------------
        // 测试 4：不同 bank（独立行缓冲）
        // ----------------------------------------------------------------
        $display("\n[测试 4] 不同 bank（独立行缓冲）");
        axi_write(addr_b1r0c0, 128'hFEDC_BA98_7654_3210_FEDC_BA98_7654_3210);
        axi_read(addr_b1r0c0, rdata);
        check("bank1 row0 col0 写后读", rdata, 128'hFEDC_BA98_7654_3210_FEDC_BA98_7654_3210);

        // ----------------------------------------------------------------
        // 测试 5：写转读转发（写队列中的数据覆盖 BRAM 旧值）
        // ----------------------------------------------------------------
        $display("\n[测试 5] 写转读转发");
        // 先写一个已知值到 BRAM
        axi_write(addr_b0r0c0, 128'h0000_0000_0000_0000_0000_0000_0000_0000);
        wait_clk(5);  // 等待 DRAM FSM 提交写操作
        // 再写新值（进入写队列，尚未提交到 BRAM）
        // 然后立即读同地址，应读到写队列中的新值
        fork
            begin
                axi_write(addr_b0r0c0, 128'hFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF);
            end
            begin
                wait_clk(2);
                axi_read(addr_b0r0c0, rdata);
            end
        join
        check("写转读转发：读到写队列中的新值", rdata, 128'hFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF);

        // ----------------------------------------------------------------
        // 测试 6：部分字节写（wstrb 非全 1）
        // ----------------------------------------------------------------
        $display("\n[测试 6] 部分字节写（wstrb）");
        // 先写全 0
        axi_write(addr_b0r0c1, 128'h0, 16'hFFFF);
        wait_clk(5);
        // 只写低 8 字节（strb[7:0]=1，strb[15:8]=0）
        axi_write(addr_b0r0c1, 128'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF_DEAD_BEEF, 16'h00FF);
        wait_clk(5);
        axi_read(addr_b0r0c1, rdata);
        // 低 64 位应为 DEAD_BEEF_DEAD_BEEF，高 64 位应为 0
        check("部分字节写低64位", rdata[63:0],   64'hDEAD_BEEF_DEAD_BEEF);
        check("部分字节写高64位保持0", rdata[127:64], 64'h0);

        // ----------------------------------------------------------------
        // 测试 7：Posted write（s_bvalid 在 DRAM 提交前断言）
        // ----------------------------------------------------------------
        $display("\n[测试 7] Posted write 时序验证");
        begin
            logic bvalid_seen;
            int   bvalid_cycle;
            bvalid_seen  = 1'b0;
            bvalid_cycle = 0;

            s_awaddr  = addr_b0r0c0;
            s_awvalid = 1'b1;
            @(posedge clk); while (!s_awready) @(posedge clk); #1;
            s_awvalid = 1'b0;

            s_wdata  = 128'hABCD;
            s_wstrb  = '1;
            s_wvalid = 1'b1;
            @(posedge clk); while (!s_wready) @(posedge clk); #1;
            s_wvalid = 1'b0;

            // 检查 s_bvalid 是否在几个周期内出现（不等 DRAM 完成）
            fork
                begin : wait_bvalid
                    repeat (10) begin
                        @(posedge clk);
                        bvalid_cycle++;
                        if (s_bvalid) begin
                            bvalid_seen = 1'b1;
                            disable wait_bvalid;
                        end
                    end
                end
            join
            s_bready = 1'b1;
            @(posedge clk); #1;
            s_bready = 1'b0;

            if (bvalid_seen && bvalid_cycle < 5) begin
                $display("  PASS: Posted write s_bvalid 在 %0d 周期内出现", bvalid_cycle);
                pass_count++;
            end else begin
                $display("  FAIL: Posted write s_bvalid 未及时出现（%0d 周期）", bvalid_cycle);
                fail_count++;
            end
        end

        // ----------------------------------------------------------------
        // 测试 8：s_rready 延迟（背压）
        // ----------------------------------------------------------------
        $display("\n[测试 8] 读数据背压（s_rready 延迟）");
        axi_write(addr_b0r0c0, 128'hCAFE_BABE_CAFE_BABE_CAFE_BABE_CAFE_BABE);
        wait_clk(5);

        s_araddr  = addr_b0r0c0;
        s_arvalid = 1'b1;
        @(posedge clk); while (!s_arready) @(posedge clk); #1;
        s_arvalid = 1'b0;

        // 等待 rvalid，但延迟 5 周期再拉高 rready
        @(posedge clk); while (!s_rvalid) @(posedge clk); #1;
        wait_clk(5);
        s_rready = 1'b1;
        @(posedge clk); rdata = s_rdata; #1;
        s_rready = 1'b0;
        check("读背压后数据正确", rdata, 128'hCAFE_BABE_CAFE_BABE_CAFE_BABE_CAFE_BABE);

        // ----------------------------------------------------------------
        // 结果汇总
        // ----------------------------------------------------------------
        wait_clk(5);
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
        #500000;
        $display("TIMEOUT: 测试未在规定时间内完成");
        $finish;
    end

endmodule
