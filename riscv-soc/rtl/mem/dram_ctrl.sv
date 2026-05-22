// ============================================================================
// dram_ctrl.sv
// ============================================================================
// Description: 单端口 DRAM 控制器，open-page 策略，DDR4 时序，BRAM 存储
//              AXI4-Lite slave 接口（64 位地址，128 位数据）
//              写队列 + posted write + 写转读转发
// ============================================================================

module dram_ctrl #(
    parameter int ADDR_WIDTH     = 64,
    parameter int DATA_WIDTH     = 128,
    parameter int STRB_WIDTH     = 16,
    parameter int NUM_BANKS      = 4,
    parameter int ROWS_PER_BANK  = 32,
    parameter int COLS_PER_ROW   = 4,
    parameter int CLK_PERIOD_NS  = 1,
    parameter int T_CL_NS        = 14,
    parameter int T_RCD_NS       = 14,
    parameter int T_RP_NS        = 14,
    parameter int T_RAS_NS       = 32,
    parameter int T_WR_NS        = 15,
    parameter int T_CTRL_NS      = 5,
    parameter int WR_QUEUE_DEPTH = 32
) (
    input  logic                    clk,
    input  logic                    rst_n,

    // AXI slave（来自仲裁器）
    input  logic [ADDR_WIDTH-1:0]   s_araddr,
    input  logic                    s_arvalid,
    output logic                    s_arready,

    output logic [DATA_WIDTH-1:0]   s_rdata,
    output logic                    s_rvalid,
    input  logic                    s_rready,

    input  logic [ADDR_WIDTH-1:0]   s_awaddr,
    input  logic                    s_awvalid,
    output logic                    s_awready,

    input  logic [DATA_WIDTH-1:0]   s_wdata,
    input  logic [STRB_WIDTH-1:0]   s_wstrb,
    input  logic                    s_wvalid,
    output logic                    s_wready,

    output logic                    s_bvalid,
    input  logic                    s_bready
);

    // ========================================================================
    // 时序参数换算（向上取整）
    // ========================================================================
    localparam int T_CL   = (T_CL_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RCD  = (T_RCD_NS  + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RP   = (T_RP_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RAS  = (T_RAS_NS  + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_WR   = (T_WR_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_CTRL = (T_CTRL_NS + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;

    localparam int T_RAS_EXTRA = (T_RAS > T_RCD + T_CL) ? (T_RAS - T_RCD - T_CL) : 0;
    localparam int LAT_MISS    = T_CTRL + T_RAS_EXTRA + T_RP + T_RCD + T_CL;
    localparam int T_INIT      = 200;  // 上电初始化等待周期

    localparam int LAT_BITS    = $clog2(LAT_MISS + T_WR + 4);

    // ========================================================================
    // 地址映射参数
    // ========================================================================
    localparam int BANK_BITS  = $clog2(NUM_BANKS);
    localparam int COL_BITS   = $clog2(COLS_PER_ROW);
    localparam int ROW_BITS   = $clog2(ROWS_PER_BANK);
    localparam int BRAM_DEPTH = ROWS_PER_BANK * COLS_PER_ROW;  // = 128
    localparam int BRAM_AW    = $clog2(BRAM_DEPTH);

    // addr[3:0]                                  = 字节偏移（忽略）
    // addr[3+BANK_BITS : 4]                      = bank 索引
    // addr[3+BANK_BITS+ROW_BITS : 4+BANK_BITS]  = 行索引
    // addr[3+BANK_BITS+ROW_BITS+COL_BITS : ...]  = 列索引
    localparam int BANK_LSB = 4;
    localparam int ROW_LSB  = BANK_LSB + BANK_BITS;
    localparam int COL_LSB  = ROW_LSB  + ROW_BITS;

    // ========================================================================
    // 写队列（字段拆分为独立打包数组，兼容 iverilog）
    // ========================================================================
    logic [WR_QUEUE_DEPTH-1:0][ADDR_WIDTH-1:0] wq_addr;
    logic [WR_QUEUE_DEPTH-1:0][DATA_WIDTH-1:0] wq_data;
    logic [WR_QUEUE_DEPTH-1:0][STRB_WIDTH-1:0] wq_strb;
    logic [WR_QUEUE_DEPTH-1:0]                 wq_valid;

    localparam int WQ_PTR_BITS = $clog2(WR_QUEUE_DEPTH);
    logic [WQ_PTR_BITS-1:0] wr_head, wr_tail;
    logic [$clog2(WR_QUEUE_DEPTH):0] wr_count;

    wire wr_full  = (wr_count == WR_QUEUE_DEPTH);
    wire wr_empty = (wr_count == 0);

    // ========================================================================
    // 写接受子 FSM（WA_IDLE → WA_DATA → WA_RESP）
    // ========================================================================
    typedef enum logic [1:0] {
        WA_IDLE,
        WA_DATA,
        WA_RESP
    } wa_state_e;

    wa_state_e wa_curr, wa_next;
    logic [ADDR_WIDTH-1:0] wa_addr_reg;

    // ========================================================================
    // DRAM 主 FSM
    // ========================================================================
    typedef enum logic [2:0] {
        ST_INIT,
        ST_IDLE,
        ST_ACTIVATE,
        ST_READ,
        ST_WRITE,
        ST_PRECHARGE
    } dram_state_e;

    dram_state_e dram_curr, dram_next;

    // 时序计数器
    logic [LAT_BITS-1:0] timing_cnt;

    // 挂起事务寄存器
    logic [ADDR_WIDTH-1:0] pending_addr_reg;
    logic                  pending_is_read_reg;

    // 行缓冲状态
    logic [NUM_BANKS-1:0][ROW_BITS-1:0] bank_open_row;
    logic [NUM_BANKS-1:0]               bank_row_valid;

    // 上电初始化计数器
    logic [8:0] init_cnt;

    // ========================================================================
    // 地址解码（组合逻辑）
    // ========================================================================
    // wr_head 对应的写队列地址（需在地址解码前声明）
    logic [ADDR_WIDTH-1:0] wq_head_addr;
    assign wq_head_addr = wq_addr[wr_head];

    logic [BANK_BITS-1:0] pending_bank;
    logic [ROW_BITS-1:0]  pending_row;
    logic [COL_BITS-1:0]  pending_col;
    logic [BRAM_AW-1:0]   pending_bram_addr;

    assign pending_bank      = pending_addr_reg[BANK_LSB + BANK_BITS - 1 : BANK_LSB];
    assign pending_row       = pending_addr_reg[ROW_LSB  + ROW_BITS  - 1 : ROW_LSB];
    assign pending_col       = pending_addr_reg[COL_LSB  + COL_BITS  - 1 : COL_LSB];
    assign pending_bram_addr = {pending_row, pending_col};

    // 行命中判断（基于 pending_addr_reg，用于非 IDLE 状态）
    logic row_hit;
    assign row_hit = bank_row_valid[pending_bank] &&
                     (bank_open_row[pending_bank] == pending_row);

    // IDLE 状态下对新请求的行命中判断
    logic [BANK_BITS-1:0] ar_bank, wh_bank;
    logic [ROW_BITS-1:0]  ar_row,  wh_row;
    assign ar_bank = s_araddr[BANK_LSB + BANK_BITS - 1 : BANK_LSB];
    assign ar_row  = s_araddr[ROW_LSB  + ROW_BITS  - 1 : ROW_LSB];
    assign wh_bank = wq_head_addr[BANK_LSB + BANK_BITS - 1 : BANK_LSB];
    assign wh_row  = wq_head_addr[ROW_LSB  + ROW_BITS  - 1 : ROW_LSB];

    logic ar_row_hit, wh_row_hit;
    assign ar_row_hit = bank_row_valid[ar_bank] && (bank_open_row[ar_bank] == ar_row);
    assign wh_row_hit = bank_row_valid[wh_bank] && (bank_open_row[wh_bank] == wh_row);

    // ========================================================================
    // BRAM 控制信号
    // ========================================================================
    logic [BRAM_AW-1:0]    bram_waddr, bram_raddr;
    logic [NUM_BANKS-1:0]  bram_we;
    logic [DATA_WIDTH-1:0] bram_wdata;
    logic [NUM_BANKS-1:0][63:0] bram_rdata_lo;
    logic [NUM_BANKS-1:0][63:0] bram_rdata_hi;

    // BRAM 实例化（每 bank 2 个，低64位 + 高64位）
    generate
        for (genvar b = 0; b < NUM_BANKS; b++) begin : gen_bram
            bram_sdp #(.WIDTH(64), .DEPTH(BRAM_DEPTH)) u_lo (
                .clk   (clk),
                .we    (bram_we[b]),
                .waddr (bram_waddr),
                .wdata (bram_wdata[63:0]),
                .raddr (bram_raddr),
                .rdata (bram_rdata_lo[b])
            );
            bram_sdp #(.WIDTH(64), .DEPTH(BRAM_DEPTH)) u_hi (
                .clk   (clk),
                .we    (bram_we[b]),
                .waddr (bram_waddr),
                .wdata (bram_wdata[127:64]),
                .raddr (bram_raddr),
                .rdata (bram_rdata_hi[b])
            );
        end
    endgenerate

    // ========================================================================
    // 写转读转发
    // ========================================================================
    logic [DATA_WIDTH-1:0] fwd_data;

    always_comb begin
        fwd_data = {bram_rdata_hi[pending_bank], bram_rdata_lo[pending_bank]};
        for (int i = 0; i < WR_QUEUE_DEPTH; i++) begin
            logic [ADDR_WIDTH-1:0] wqa;
            logic [DATA_WIDTH-1:0] wqd;
            logic [STRB_WIDTH-1:0] wqs;
            wqa = wq_addr[i];
            wqd = wq_data[i];
            wqs = wq_strb[i];
            if (wq_valid[i] &&
                (wqa[ADDR_WIDTH-1:4] == pending_addr_reg[ADDR_WIDTH-1:4])) begin
                for (int b = 0; b < STRB_WIDTH; b++) begin
                    if (wqs[b])
                        fwd_data[b*8 +: 8] = wqd[b*8 +: 8];
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dram_curr <= ST_INIT;
            wa_curr   <= WA_IDLE;
        end else begin
            dram_curr <= dram_next;
            wa_curr   <= wa_next;
        end
    end

    // ========================================================================
    // Segment 2：DRAM 主 FSM 次态逻辑
    // ========================================================================
    always_comb begin
        dram_next = dram_curr;
        case (dram_curr)
            ST_INIT: begin
                if (init_cnt == '0) dram_next = ST_IDLE;
            end

            ST_IDLE: begin
                if (s_arvalid) begin
                    // 读请求优先
                    if (ar_row_hit)
                        dram_next = ST_READ;
                    else if (!bank_row_valid[ar_bank])
                        dram_next = ST_ACTIVATE;
                    else
                        dram_next = ST_PRECHARGE;
                end else if (!wr_empty) begin
                    // 写请求
                    if (wh_row_hit)
                        dram_next = ST_WRITE;
                    else if (!bank_row_valid[wh_bank])
                        dram_next = ST_ACTIVATE;
                    else
                        dram_next = ST_PRECHARGE;
                end
            end

            ST_PRECHARGE: begin
                if (timing_cnt == '0) dram_next = ST_ACTIVATE;
            end

            ST_ACTIVATE: begin
                if (timing_cnt == '0) begin
                    if (pending_is_read_reg)
                        dram_next = ST_READ;
                    else
                        dram_next = ST_WRITE;
                end
            end

            ST_READ: begin
                if (timing_cnt == '0) dram_next = ST_IDLE;
            end

            ST_WRITE: begin
                if (timing_cnt == '0) dram_next = ST_IDLE;
            end

            default: dram_next = ST_IDLE;
        endcase
    end

    // ========================================================================
    // Segment 2：写接受子 FSM 次态逻辑
    // ========================================================================
    always_comb begin
        wa_next = wa_curr;
        case (wa_curr)
            WA_IDLE: if (s_awvalid && !wr_full) wa_next = WA_DATA;
            WA_DATA: if (s_wvalid)              wa_next = WA_RESP;
            WA_RESP: if (s_bready)              wa_next = WA_IDLE;
            default: wa_next = WA_IDLE;
        endcase
    end

    // ========================================================================
    // 时序逻辑：计数器、寄存器、队列
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            init_cnt          <= T_INIT - 1;
            timing_cnt        <= '0;
            pending_addr_reg  <= '0;
            pending_is_read_reg <= 1'b0;
            wa_addr_reg       <= '0;
            wr_head           <= '0;
            wr_tail           <= '0;
            wr_count          <= '0;
            for (int i = 0; i < NUM_BANKS; i++) begin
                bank_open_row[i]  <= '0;
                bank_row_valid[i] <= 1'b0;
            end
            for (int i = 0; i < WR_QUEUE_DEPTH; i++) begin
                wq_valid[i] <= 1'b0;
            end        end else begin
            // 上电初始化计数
            if (dram_curr == ST_INIT && init_cnt != '0)
                init_cnt <= init_cnt - 1'b1;

            // 时序计数器
            if (timing_cnt != '0)
                timing_cnt <= timing_cnt - 1'b1;

            // 进入新状态时加载计数器，锁存挂起地址（仅在状态转换时）
            if (dram_next != dram_curr) begin
                case (dram_next)
                    ST_PRECHARGE: begin
                        timing_cnt <= T_RP - 1;
                        // 锁存挂起地址（从 IDLE 进入）
                        if (dram_curr == ST_IDLE) begin
                            if (s_arvalid) begin
                                pending_addr_reg    <= s_araddr;
                                pending_is_read_reg <= 1'b1;
                            end else begin
                                pending_addr_reg    <= wq_addr[wr_head];
                                pending_is_read_reg <= 1'b0;
                            end
                        end
                    end
                    ST_ACTIVATE: begin
                        timing_cnt <= T_RCD - 1;
                        if (dram_curr == ST_IDLE) begin
                            if (s_arvalid) begin
                                pending_addr_reg    <= s_araddr;
                                pending_is_read_reg <= 1'b1;
                            end else begin
                                pending_addr_reg    <= wq_addr[wr_head];
                                pending_is_read_reg <= 1'b0;
                            end
                        end
                        // 更新行缓冲（ACTIVATE 时）
                        if (dram_curr == ST_PRECHARGE || dram_curr == ST_IDLE) begin
                            bank_open_row[pending_bank]  <= pending_row;
                            bank_row_valid[pending_bank] <= 1'b1;
                        end
                    end
                    ST_READ: begin
                        timing_cnt <= T_CL - 1;
                        if (dram_curr == ST_IDLE) begin
                            pending_addr_reg    <= s_araddr;
                            pending_is_read_reg <= 1'b1;
                        end
                    end
                    ST_WRITE: begin
                        timing_cnt <= T_WR - 1;
                        if (dram_curr == ST_IDLE) begin
                            pending_addr_reg    <= wq_addr[wr_head];
                            pending_is_read_reg <= 1'b0;
                        end
                    end
                    default: ;
                endcase
            end

            // 写队列入队（写接受子 FSM）
            if (wa_curr == WA_DATA && s_wvalid) begin
                wq_addr[wr_tail] <= wa_addr_reg;
                wq_data[wr_tail] <= s_wdata;
                wq_strb[wr_tail] <= s_wstrb;
                wq_valid[wr_tail] <= 1'b1;
                wr_tail           <= wr_tail + 1'b1;
                wr_count          <= wr_count + 1'b1;
            end

            // 写队列出队（DRAM FSM 提交写操作）
            if (dram_curr == ST_WRITE && timing_cnt == '0) begin
                wq_valid[wr_head] <= 1'b0;
                wr_head           <= wr_head + 1'b1;
                wr_count          <= wr_count - 1'b1;
            end

            // 锁存写地址
            if (wa_curr == WA_IDLE && s_awvalid && !wr_full)
                wa_addr_reg <= s_awaddr;
        end
    end

    // ========================================================================
    // BRAM 控制（组合逻辑）
    // ========================================================================
    always_comb begin
        bram_waddr = pending_bram_addr;
        bram_raddr = pending_bram_addr;
        bram_wdata = wq_data[wr_head];

        for (int b = 0; b < NUM_BANKS; b++)
            bram_we[b] = 1'b0;

        // 写提交：ST_WRITE 最后一拍
        if (dram_curr == ST_WRITE && timing_cnt == '0)
            bram_we[pending_bank] = 1'b1;

        // 读地址提前一拍（吸收 BRAM 同步读延迟）
        // ST_ACTIVATE 最后一拍驱动 raddr，ST_READ 第一拍数据有效
        if (dram_curr == ST_ACTIVATE && timing_cnt == '0)
            bram_raddr = pending_bram_addr;
    end

    // ========================================================================
    // Segment 3：输出逻辑
    // ========================================================================

    // 读响应寄存器
    logic [DATA_WIDTH-1:0] s_rdata_reg;
    logic                  s_rvalid_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_rdata_reg  <= '0;
            s_rvalid_reg <= 1'b0;
        end else begin
            if (dram_curr == ST_READ && timing_cnt == '0) begin
                s_rdata_reg  <= fwd_data;
                s_rvalid_reg <= 1'b1;
            end else if (s_rvalid_reg && s_rready) begin
                s_rvalid_reg <= 1'b0;
            end
        end
    end

    assign s_rdata  = s_rdata_reg;
    assign s_rvalid = s_rvalid_reg;

    // AXI 握手信号
    assign s_arready = (dram_curr == ST_IDLE) && !s_rvalid_reg;
    assign s_awready = (wa_curr == WA_IDLE) && !wr_full;
    assign s_wready  = (wa_curr == WA_DATA);
    assign s_bvalid  = (wa_curr == WA_RESP);

endmodule
