// ============================================================================
// axi_arbiter.sv
// ============================================================================
// Description: FR-FCFS 多 master AXI 仲裁器
//              支持 N_MASTERS 个 AXI slave 端口，输出单个 AXI master 端口
//              读优先于写；同类请求中优先选行命中（FR-FCFS）
//              写接受 posted（s_bvalid 在 DRAM 提交前即断言）
// ============================================================================

module axi_arbiter #(
    parameter int N_MASTERS      = 4,
    parameter int ADDR_WIDTH     = 64,
    parameter int DATA_WIDTH     = 128,
    parameter int STRB_WIDTH     = 16,
    parameter int NUM_BANKS      = 4,
    parameter int ROWS_PER_BANK  = 32,
    parameter int CLK_PERIOD_NS  = 1,
    parameter int T_CL_NS        = 14,
    parameter int T_RCD_NS       = 14,
    parameter int T_RP_NS        = 14,
    parameter int T_RAS_NS       = 32,
    parameter int T_WR_NS        = 15,
    parameter int T_CTRL_NS      = 5,
    parameter int RD_QUEUE_DEPTH = 32,
    parameter int WR_QUEUE_DEPTH = 32
) (
    input  logic clk,
    input  logic rst_n,

    // N 个 slave 端口（打包数组）
    input  logic [ADDR_WIDTH-1:0] s_araddr  [N_MASTERS],
    input  logic [N_MASTERS-1:0]  s_arvalid,
    output logic [N_MASTERS-1:0]  s_arready,

    output logic [DATA_WIDTH-1:0] s_rdata   [N_MASTERS],
    output logic [N_MASTERS-1:0]  s_rvalid,
    input  logic [N_MASTERS-1:0]  s_rready,

    input  logic [ADDR_WIDTH-1:0] s_awaddr  [N_MASTERS],
    input  logic [N_MASTERS-1:0]  s_awvalid,
    output logic [N_MASTERS-1:0]  s_awready,

    input  logic [DATA_WIDTH-1:0] s_wdata   [N_MASTERS],
    input  logic [STRB_WIDTH-1:0] s_wstrb   [N_MASTERS],
    input  logic [N_MASTERS-1:0]  s_wvalid,
    output logic [N_MASTERS-1:0]  s_wready,

    output logic [N_MASTERS-1:0]  s_bvalid,
    input  logic [N_MASTERS-1:0]  s_bready,

    // 单 master 端口（连接 dram_ctrl）
    output logic [ADDR_WIDTH-1:0] m_araddr,
    output logic                  m_arvalid,
    input  logic                  m_arready,

    input  logic [DATA_WIDTH-1:0] m_rdata,
    input  logic                  m_rvalid,
    output logic                  m_rready,

    output logic [ADDR_WIDTH-1:0] m_awaddr,
    output logic                  m_awvalid,
    input  logic                  m_awready,

    output logic [DATA_WIDTH-1:0] m_wdata,
    output logic [STRB_WIDTH-1:0] m_wstrb,
    output logic                  m_wvalid,
    input  logic                  m_wready,

    input  logic                  m_bvalid,
    output logic                  m_bready
);

    // ========================================================================
    // 地址映射参数（与 dram_ctrl 一致，用于行命中判断）
    // ========================================================================
    localparam int BANK_BITS = $clog2(NUM_BANKS);
    localparam int ROW_BITS  = $clog2(ROWS_PER_BANK);
    localparam int BANK_LSB  = 4;
    localparam int ROW_LSB   = BANK_LSB + BANK_BITS;
    localparam int M_BITS    = $clog2(N_MASTERS);

    // ========================================================================
    // 读队列（字段拆分为独立打包数组，兼容 iverilog）
    // ========================================================================
    logic [RD_QUEUE_DEPTH-1:0][ADDR_WIDTH-1:0] rq_addr;
    logic [RD_QUEUE_DEPTH-1:0][M_BITS-1:0]     rq_mid;

    localparam int RQ_PTR_BITS = $clog2(RD_QUEUE_DEPTH);
    logic [RQ_PTR_BITS-1:0] rd_head, rd_tail;
    logic [$clog2(RD_QUEUE_DEPTH):0] rd_count;

    wire rd_full  = (rd_count == RD_QUEUE_DEPTH);
    wire rd_empty = (rd_count == 0);

    // ========================================================================
    // 写队列（字段拆分为独立打包数组，兼容 iverilog）
    // ========================================================================
    logic [WR_QUEUE_DEPTH-1:0][ADDR_WIDTH-1:0] wq_addr;
    logic [WR_QUEUE_DEPTH-1:0][DATA_WIDTH-1:0] wq_data;
    logic [WR_QUEUE_DEPTH-1:0][STRB_WIDTH-1:0] wq_strb;
    logic [WR_QUEUE_DEPTH-1:0][M_BITS-1:0]     wq_mid;

    localparam int WQ_PTR_BITS = $clog2(WR_QUEUE_DEPTH);
    logic [WQ_PTR_BITS-1:0] wr_head, wr_tail;
    logic [$clog2(WR_QUEUE_DEPTH):0] wr_count;

    wire wr_full  = (wr_count == WR_QUEUE_DEPTH);
    wire wr_empty = (wr_count == 0);

    // ========================================================================
    // 行缓冲影子寄存器（与 dram_ctrl 同步更新）
    // ========================================================================
    logic [NUM_BANKS-1:0][ROW_BITS-1:0] arb_bank_open_row;
    logic [NUM_BANKS-1:0]               arb_bank_row_valid;

    // ========================================================================
    // 调度 FSM
    // ========================================================================
    typedef enum logic [1:0] {
        ARB_IDLE,
        ARB_READ,
        ARB_WRITE
    } arb_state_e;

    arb_state_e arb_curr, arb_next;

    logic [M_BITS-1:0]     active_master;
    logic [ADDR_WIDTH-1:0] active_addr;
    logic [DATA_WIDTH-1:0] active_wdata;
    logic [STRB_WIDTH-1:0] active_wstrb;

    // ========================================================================
    // 每 master 写接受子 FSM
    // ========================================================================
    typedef enum logic [1:0] {
        WA_IDLE,
        WA_DATA,
        WA_RESP
    } wa_state_e;

    wa_state_e [N_MASTERS-1:0] wa_curr, wa_next_s;
    logic [N_MASTERS-1:0][ADDR_WIDTH-1:0] wa_addr_reg;

    // ========================================================================
    // FR-FCFS 选择逻辑（组合逻辑）
    // ========================================================================
    // 读队列 FR-FCFS 扫描
    logic [RQ_PTR_BITS-1:0] rd_sel_idx;
    logic                   rd_hit_found;

    always_comb begin
        rd_sel_idx  = rd_head;
        rd_hit_found = 1'b0;
        for (int i = 0; i < RD_QUEUE_DEPTH; i++) begin
            logic [RQ_PTR_BITS-1:0] idx;
            logic [BANK_BITS-1:0]   bank;
            logic [ROW_BITS-1:0]    row;
            idx  = (rd_head + RQ_PTR_BITS'(i)) % RD_QUEUE_DEPTH;
            bank = rq_addr[idx][BANK_LSB + BANK_BITS - 1 : BANK_LSB];
            row  = rq_addr[idx][ROW_LSB  + ROW_BITS  - 1 : ROW_LSB];
            if (i < rd_count && !rd_hit_found &&
                arb_bank_row_valid[bank] && (arb_bank_open_row[bank] == row)) begin
                rd_sel_idx   = idx;
                rd_hit_found = 1'b1;
            end
        end
    end

    // 写队列 FR-FCFS 扫描
    logic [WQ_PTR_BITS-1:0] wr_sel_idx;
    logic                   wr_hit_found;

    always_comb begin
        wr_sel_idx   = wr_head;
        wr_hit_found = 1'b0;
        for (int i = 0; i < WR_QUEUE_DEPTH; i++) begin
            logic [WQ_PTR_BITS-1:0] idx;
            logic [BANK_BITS-1:0]   bank;
            logic [ROW_BITS-1:0]    row;
            idx  = (wr_head + WQ_PTR_BITS'(i)) % WR_QUEUE_DEPTH;
            bank = wq_addr[idx][BANK_LSB + BANK_BITS - 1 : BANK_LSB];
            row  = wq_addr[idx][ROW_LSB  + ROW_BITS  - 1 : ROW_LSB];
            if (i < wr_count && !wr_hit_found &&
                arb_bank_row_valid[bank] && (arb_bank_open_row[bank] == row)) begin
                wr_sel_idx   = idx;
                wr_hit_found = 1'b1;
            end
        end
    end

    // ========================================================================
    // Segment 1：状态寄存器
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            arb_curr <= ARB_IDLE;
            for (int i = 0; i < N_MASTERS; i++)
                wa_curr[i] <= WA_IDLE;
        end else begin
            arb_curr <= arb_next;
            for (int i = 0; i < N_MASTERS; i++)
                wa_curr[i] <= wa_next_s[i];
        end
    end

    // ========================================================================
    // Segment 2：调度 FSM 次态逻辑
    // ========================================================================
    always_comb begin
        arb_next = arb_curr;
        case (arb_curr)
            ARB_IDLE: begin
                if (!rd_empty)
                    arb_next = ARB_READ;
                else if (!wr_empty)
                    arb_next = ARB_WRITE;
            end
            ARB_READ:  if (m_rvalid && m_rready)  arb_next = ARB_IDLE;
            ARB_WRITE: if (m_bvalid && m_bready)  arb_next = ARB_IDLE;
            default:   arb_next = ARB_IDLE;
        endcase
    end

    // ========================================================================
    // Segment 2：每 master 写接受子 FSM 次态逻辑
    // ========================================================================
    always_comb begin
        for (int i = 0; i < N_MASTERS; i++) begin
            wa_next_s[i] = wa_curr[i];
            case (wa_curr[i])
                WA_IDLE: if (s_awvalid[i] && !wr_full) wa_next_s[i] = WA_DATA;
                WA_DATA: if (s_wvalid[i])              wa_next_s[i] = WA_RESP;
                WA_RESP: if (s_bready[i])              wa_next_s[i] = WA_IDLE;
                default: wa_next_s[i] = WA_IDLE;
            endcase
        end
    end

    // ========================================================================
    // 时序逻辑：队列、寄存器
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_head    <= '0;
            rd_tail    <= '0;
            rd_count   <= '0;
            wr_head    <= '0;
            wr_tail    <= '0;
            wr_count   <= '0;
            active_master <= '0;
            active_addr   <= '0;
            active_wdata  <= '0;
            active_wstrb  <= '0;
            for (int i = 0; i < NUM_BANKS; i++) begin
                arb_bank_open_row[i]  <= '0;
                arb_bank_row_valid[i] <= 1'b0;
            end
            for (int i = 0; i < N_MASTERS; i++)
                wa_addr_reg[i] <= '0;
        end else begin
            // 读队列入队：任意 master 的 AR 通道
            for (int i = 0; i < N_MASTERS; i++) begin
                if (s_arvalid[i] && s_arready[i]) begin
                    rq_addr[rd_tail] <= s_araddr[i];
                    rq_mid[rd_tail]  <= M_BITS'(i);
                    rd_tail  <= rd_tail + 1'b1;
                    rd_count <= rd_count + 1'b1;
                end
            end

            // 写队列入队：写接受子 FSM WA_DATA 阶段
            for (int i = 0; i < N_MASTERS; i++) begin
                if (wa_curr[i] == WA_DATA && s_wvalid[i]) begin
                    wq_addr[wr_tail] <= wa_addr_reg[i];
                    wq_data[wr_tail] <= s_wdata[i];
                    wq_strb[wr_tail] <= s_wstrb[i];
                    wq_mid[wr_tail]  <= M_BITS'(i);
                    wr_tail  <= wr_tail + 1'b1;
                    wr_count <= wr_count + 1'b1;
                end
            end

            // 锁存写地址
            for (int i = 0; i < N_MASTERS; i++) begin
                if (wa_curr[i] == WA_IDLE && s_awvalid[i] && !wr_full)
                    wa_addr_reg[i] <= s_awaddr[i];
            end

            // 调度 FSM：从 IDLE 出队并锁存事务
            if (arb_curr == ARB_IDLE) begin
                if (!rd_empty) begin
                    // FR-FCFS 读出队（填洞技巧）
                    active_master <= rq_mid[rd_sel_idx];
                    active_addr   <= rq_addr[rd_sel_idx];
                    if (rd_sel_idx != rd_head) begin
                        rq_addr[rd_sel_idx] <= rq_addr[rd_head];
                        rq_mid[rd_sel_idx]  <= rq_mid[rd_head];
                    end
                    rd_head  <= rd_head + 1'b1;
                    rd_count <= rd_count - 1'b1;
                end else if (!wr_empty) begin
                    // FR-FCFS 写出队（填洞技巧）
                    active_master <= wq_mid[wr_sel_idx];
                    active_addr   <= wq_addr[wr_sel_idx];
                    active_wdata  <= wq_data[wr_sel_idx];
                    active_wstrb  <= wq_strb[wr_sel_idx];
                    if (wr_sel_idx != wr_head) begin
                        wq_addr[wr_sel_idx] <= wq_addr[wr_head];
                        wq_data[wr_sel_idx] <= wq_data[wr_head];
                        wq_strb[wr_sel_idx] <= wq_strb[wr_head];
                        wq_mid[wr_sel_idx]  <= wq_mid[wr_head];
                    end
                    wr_head  <= wr_head + 1'b1;
                    wr_count <= wr_count - 1'b1;
                end
            end

            // 更新行缓冲影子寄存器（在读/写完成时）
            if ((arb_curr == ARB_READ  && m_rvalid && m_rready) ||
                (arb_curr == ARB_WRITE && m_bvalid && m_bready)) begin
                logic [BANK_BITS-1:0] done_bank;
                logic [ROW_BITS-1:0]  done_row;
                done_bank = active_addr[BANK_LSB + BANK_BITS - 1 : BANK_LSB];
                done_row  = active_addr[ROW_LSB  + ROW_BITS  - 1 : ROW_LSB];
                arb_bank_open_row[done_bank]  <= done_row;
                arb_bank_row_valid[done_bank] <= 1'b1;
            end
        end
    end

    // ========================================================================
    // Segment 3：输出逻辑
    // ========================================================================

    // 读地址通道：ARB_IDLE 时发出（下一拍进入 ARB_READ）
    assign m_araddr  = active_addr;
    assign m_arvalid = (arb_curr == ARB_IDLE) && !rd_empty;

    // 写地址 + 写数据通道
    assign m_awaddr  = active_addr;
    assign m_awvalid = (arb_curr == ARB_IDLE) && rd_empty && !wr_empty;
    assign m_wdata   = active_wdata;
    assign m_wstrb   = active_wstrb;
    assign m_wvalid  = (arb_curr == ARB_IDLE) && rd_empty && !wr_empty;

    // 读数据回传给对应 master
    assign m_rready  = (arb_curr == ARB_READ) ? s_rready[active_master] : 1'b0;

    always_comb begin
        for (int i = 0; i < N_MASTERS; i++) begin
            s_rdata[i]  = m_rdata;
            s_rvalid[i] = (arb_curr == ARB_READ) && m_rvalid && (active_master == i[M_BITS-1:0]);
        end
    end

    // 写响应回传
    assign m_bready = (arb_curr == ARB_WRITE) ? s_bready[active_master] : 1'b0;

    // 读地址 ready：队列未满时接受所有 master
    always_comb begin
        for (int i = 0; i < N_MASTERS; i++)
            s_arready[i] = !rd_full;
    end

    // 写地址 ready：每 master 独立子 FSM
    always_comb begin
        for (int i = 0; i < N_MASTERS; i++) begin
            s_awready[i] = (wa_curr[i] == WA_IDLE) && !wr_full;
            s_wready[i]  = (wa_curr[i] == WA_DATA);
            s_bvalid[i]  = (wa_curr[i] == WA_RESP);
        end
    end

endmodule
