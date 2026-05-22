// ============================================================================
// AXI4-Lite 单端口内存模型
// 功能列表：
//   1. 单端口 SRAM        ：读写严格串行，不能同时访问 mem[]
//   2. 独立读写队列        ：rd_queue / wr_queue，各自立即握手
//   3. Posted Write       ：写数据进 wr_queue 后立即返回 BVALID
//   4. 读绝对优先          ：rd_queue 非空就先读，读队空才消费写队
//   5. 写读数据转发        ：读取时扫描 wr_queue，将未落地写项覆盖到结果上
//   6. 多 Bank 行缓冲     ：NUM_BANKS 个 bank 各自独立追踪 open row，
//                           行命中判断按"同 bank、同 row"计算
//
// 地址映射（标准交织）：
//   addr[COL_SHIFT-1         : 0             ] = 列偏移（128-bit 对齐，恒 0）
//   addr[COL_SHIFT+BANK_BITS-1 : COL_SHIFT   ] = bank 索引
//   addr[ADDR_WIDTH-1        : COL_SHIFT+BANK_BITS] = 行号
//
// 时序参数（均以 ns 为单位，按 CLK_PERIOD_NS 自动换算成 cycle 数，向上取整）：
//   CLK_PERIOD_NS  : 时钟周期（默认 10ns = 100MHz）
//   T_CL_NS        : CAS Latency，列地址选通到数据就绪（DDR3-1600 CL11 ≈ 14ns）
//   T_RCD_NS       : RAS-to-CAS Delay，行激活到可发列命令（DDR3-1600 ≈ 14ns）
//   T_RP_NS        : Row Precharge，关闭行到可激活新行（DDR3-1600 ≈ 14ns）
//   T_RAS_NS       : Min Row Active，行必须保持激活的最短时间（DDR3-1600 ≈ 35ns）
//   T_WR_NS        : Write Recovery，写命令后到 Precharge 的最短间隔（DDR3 ≈ 15ns）
//   T_CTRL_NS      : 控制器自身开销（AXI 流水线 + MIG 命令队列，默认 30ns）
//
//   行命中延迟 = T_CTRL + T_CL
//   行缺失延迟 = T_CTRL + max(T_RAS, T_RCD+T_CL) + T_RP + T_CL
//                        ↑ tRAS 约束：行被激活后至少等 tRAS 才能 Precharge
//
// 其他参数：
//   NUM_BANKS      : bank 数量，必须为 2 的幂（默认 4）
//   RD_QUEUE_DEPTH : 读请求队列深度，必须为 2 的幂（默认 4）
//   WR_QUEUE_DEPTH : 写请求队列深度，必须为 2 的幂（默认 8）
// ============================================================================

module axi_memory #(
    parameter int ADDR_WIDTH     = 32,
    parameter int MEM_SIZE       = 1024,        // 32-bit 字数量
    // ------ 时钟 ------
    parameter int CLK_PERIOD_NS  = 10,          // 时钟周期（ns），默认 100MHz
    // ------ DRAM 时序（ns）：参考 DDR3-1600 CL11 ------
    parameter int T_CL_NS        = 14,          // CAS Latency
    parameter int T_RCD_NS       = 14,          // RAS-to-CAS Delay
    parameter int T_RP_NS        = 14,          // Row Precharge
    parameter int T_RAS_NS       = 35,          // Min Row Active Time
    parameter int T_WR_NS        = 15,          // Write Recovery before Precharge
    parameter int T_CTRL_NS      = 30,          // 控制器流水线开销
    // ------ 队列 / Bank ------
    parameter int NUM_BANKS      = 4,           // bank 数量，必须为 2 的幂
    parameter int RD_QUEUE_DEPTH = 4,           // 读请求队列深度，必须为 2 的幂
    parameter int WR_QUEUE_DEPTH = 8            // 写请求队列深度，必须为 2 的幂
) (
    input  logic                  clk,
    input  logic                  rst_n,

    // AXI4-Lite 读地址通道
    input  logic [ADDR_WIDTH-1:0] axi_araddr,
    input  logic [2:0]            axi_arprot,
    input  logic                  axi_arvalid,
    output logic                  axi_arready,

    // AXI4-Lite 读数据通道（128-bit）
    output logic [127:0]          axi_rdata,
    output logic [1:0]            axi_rresp,
    output logic                  axi_rvalid,
    input  logic                  axi_rready,

    // AXI4-Lite 写地址通道
    input  logic [ADDR_WIDTH-1:0] axi_awaddr,
    input  logic [2:0]            axi_awprot,
    input  logic                  axi_awvalid,
    output logic                  axi_awready,

    // AXI4-Lite 写数据通道（128-bit）
    input  logic [127:0]          axi_wdata,
    input  logic [15:0]           axi_wstrb,
    input  logic                  axi_wvalid,
    output logic                  axi_wready,

    // AXI4-Lite 写响应通道
    output logic [1:0]            axi_bresp,
    output logic                  axi_bvalid,
    input  logic                  axi_bready
);

    // ========================================================================
    // 本地参数：ns → cycle 换算（向上取整），以及派生延迟
    // ========================================================================
    localparam int WADDR_BITS  = $clog2(MEM_SIZE);

    // ns → cycle，ceiling division：cyc = (ns + period - 1) / period
    localparam int T_CL   = (T_CL_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RCD  = (T_RCD_NS  + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RP   = (T_RP_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RAS  = (T_RAS_NS  + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_WR   = (T_WR_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_CTRL = (T_CTRL_NS + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;

    // tRAS 约束：行激活后必须等 tRAS 才能 Precharge。
    // 假设行命中时距上次激活已经过了 tRCD+tCL，
    // 所以 miss 时额外需要等待 max(0, tRAS - tRCD - tCL) 个 cycle。
    localparam int T_RAS_EXTRA = (T_RAS > T_RCD + T_CL) ? (T_RAS - T_RCD - T_CL) : 0;

    // 行命中延迟 = 控制器开销 + CAS Latency
    localparam int LAT_HIT  = T_CTRL + T_CL;
    // 行缺失延迟 = 控制器开销 + tRAS余量 + Precharge + Activate + CAS
    localparam int LAT_MISS = T_CTRL + T_RAS_EXTRA + T_RP + T_RCD + T_CL;

    localparam int LAT_BITS = $clog2(LAT_MISS + 2);

    // 地址字段划分
    localparam int COL_SHIFT   = 4;                      // 128-bit = 16 字节，addr[3:0] 为列偏移
    localparam int BANK_BITS   = $clog2(NUM_BANKS);      // bank 索引位宽
    localparam int ROW_SHIFT   = COL_SHIFT + BANK_BITS;  // addr[ROW_SHIFT] 以上为行号

    // 读队列指针参数
    localparam int RQ_IDX_BITS = $clog2(RD_QUEUE_DEPTH);
    localparam int RQ_PTR_BITS = RQ_IDX_BITS + 1;

    // 写队列指针参数
    localparam int WQ_IDX_BITS = $clog2(WR_QUEUE_DEPTH);
    localparam int WQ_PTR_BITS = WQ_IDX_BITS + 1;

    // ========================================================================
    // 内存数组（单端口）
    // ========================================================================
    logic [31:0] mem [0:MEM_SIZE-1];

    // ========================================================================
    // 多 Bank 行缓冲状态
    // 每个 bank 独立记录当前打开的行号，命中判断互不干扰
    // ========================================================================
    logic [ADDR_WIDTH-1:ROW_SHIFT] bank_open_row  [0:NUM_BANKS-1];
    logic                          bank_row_valid  [0:NUM_BANKS-1];

    // 从地址提取 bank 索引和行号的辅助函数
    function automatic int get_bank(input logic [ADDR_WIDTH-1:0] addr);
        return int'(addr[ROW_SHIFT-1:COL_SHIFT]);
    endfunction

    function automatic logic bank_hit(
        input logic [ADDR_WIDTH-1:0] addr
    );
        automatic int b = get_bank(addr);
        return bank_row_valid[b] &&
               (addr[ADDR_WIDTH-1:ROW_SHIFT] == bank_open_row[b]);
    endfunction

    // ========================================================================
    // 读请求队列（rd_queue）
    // 仅存储地址；rd_tail 由 AR 接受逻辑驱动，rd_head 由 port SM 驱动
    // ========================================================================
    logic [ADDR_WIDTH-1:0]  rd_queue [0:RD_QUEUE_DEPTH-1];
    logic [RQ_PTR_BITS-1:0] rd_head;
    logic [RQ_PTR_BITS-1:0] rd_tail;

    wire rd_full  = (rd_head[RQ_PTR_BITS-1] != rd_tail[RQ_PTR_BITS-1]) &&
                    (rd_head[RQ_IDX_BITS-1:0] == rd_tail[RQ_IDX_BITS-1:0]);
    wire rd_empty = (rd_head == rd_tail);

    assign axi_arready = !rd_full;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_tail <= '0;
        end else begin
            if (axi_arvalid && !rd_full) begin
                rd_queue[rd_tail[RQ_IDX_BITS-1:0]] <= axi_araddr;
                rd_tail <= rd_tail + 1'b1;
            end
        end
    end

    // ========================================================================
    // 写请求队列（wr_queue）
    // 存储地址+数据+字节使能；wr_tail 由 wa SM 驱动，wr_head 由 port SM 驱动
    // ========================================================================
    typedef struct packed {
        logic [ADDR_WIDTH-1:0] addr;
        logic [127:0]          data;
        logic [15:0]           strb;
    } wr_entry_t;

    wr_entry_t              wr_queue [0:WR_QUEUE_DEPTH-1];
    logic [WQ_PTR_BITS-1:0] wr_head;
    logic [WQ_PTR_BITS-1:0] wr_tail;

    wire wr_full  = (wr_head[WQ_PTR_BITS-1] != wr_tail[WQ_PTR_BITS-1]) &&
                    (wr_head[WQ_IDX_BITS-1:0] == wr_tail[WQ_IDX_BITS-1:0]);
    wire wr_empty = (wr_head == wr_tail);

    // ========================================================================
    // 写接受状态机（AW / W / B）
    // 职责：快速吸收写请求进 wr_queue，数据进队后立即返回 BVALID（Posted Write）
    // ========================================================================
    typedef enum logic [1:0] { WA_IDLE, WA_DATA, WA_RESP } wa_state_e;
    wa_state_e wa_state;

    logic [ADDR_WIDTH-1:0] wa_addr_reg;

    assign axi_awready = (wa_state == WA_IDLE) && !wr_full;
    assign axi_wready  = (wa_state == WA_DATA) && !wr_full;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wa_state    <= WA_IDLE;
            wa_addr_reg <= '0;
            wr_tail     <= '0;
            axi_bvalid  <= 1'b0;
            axi_bresp   <= 2'b00;
        end else begin
            case (wa_state)
                WA_IDLE: begin
                    if (axi_awvalid && !wr_full) begin
                        wa_addr_reg <= axi_awaddr;
                        wa_state    <= WA_DATA;
                    end
                end
                WA_DATA: begin
                    if (axi_wvalid && !wr_full) begin
                        wr_queue[wr_tail[WQ_IDX_BITS-1:0]].addr <= wa_addr_reg;
                        wr_queue[wr_tail[WQ_IDX_BITS-1:0]].data <= axi_wdata;
                        wr_queue[wr_tail[WQ_IDX_BITS-1:0]].strb <= axi_wstrb;
                        wr_tail    <= wr_tail + 1'b1;
                        axi_bvalid <= 1'b1;
                        axi_bresp  <= 2'b00;
                        wa_state   <= WA_RESP;
                    end
                end
                WA_RESP: begin
                    if (axi_bready) begin
                        axi_bvalid <= 1'b0;
                        wa_state   <= WA_IDLE;
                    end
                end
                default: wa_state <= WA_IDLE;
            endcase
        end
    end

    // ========================================================================
    // 单端口状态机（从 rd_queue / wr_queue 串行访问 mem[]）
    // 仲裁规则：rd_queue 非空 → 优先读；rd_queue 空且 wr_queue 非空 → 写
    // ========================================================================
    typedef enum logic [1:0] {
        P_IDLE,
        P_READ_WAIT,
        P_READ_RESP,
        P_WRITE_WAIT
    } port_state_e;
    port_state_e port_state;

    logic [ADDR_WIDTH-1:0] p_rd_addr;
    wr_entry_t             p_wr_entry;
    logic [LAT_BITS-1:0]   p_cnt;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            port_state <= P_IDLE;
            p_rd_addr  <= '0;
            p_wr_entry <= '0;
            p_cnt      <= '0;
            rd_head    <= '0;
            wr_head    <= '0;
            axi_rdata  <= '0;
            axi_rvalid <= 1'b0;
            axi_rresp  <= 2'b00;
            for (int b = 0; b < NUM_BANKS; b++) begin
                bank_open_row[b] <= '0;
                bank_row_valid[b] <= 1'b0;
            end
        end else begin
            case (port_state)

                // FR-FCFS 仲裁：
                //   读队非空 → 扫描 rd_queue 找最老的行命中项，优先服务；
                //              无命中则服务队头（FCFS 回退）
                //   读队空   → 对 wr_queue 做同样的 FR-FCFS 选择
                // 出队机制：选中项不在队头时，将队头移到选中项的槽位，
                //           然后推进 head 指针，保持其余项的相对 FIFO 顺序。
                P_IDLE: begin
                    if (!rd_empty) begin
                        begin : fcfs_rd
                            logic [RQ_PTR_BITS-1:0] cnt;
                            int   head_idx, sel_idx;
                            logic hit_found;

                            cnt       = rd_tail - rd_head;
                            head_idx  = int'(rd_head[RQ_IDX_BITS-1:0]);
                            sel_idx   = head_idx;
                            hit_found = 1'b0;

                            // 从队头向队尾扫描，找最老的行命中项
                            for (int i = 0; i < RD_QUEUE_DEPTH; i++) begin
                                if (i < int'(cnt) && !hit_found) begin
                                    int idx;
                                    idx = (head_idx + i) & (RD_QUEUE_DEPTH - 1);
                                    if (bank_hit(rd_queue[idx])) begin
                                        sel_idx   = idx;
                                        hit_found = 1'b1;
                                    end
                                end
                            end

                            // 锁存选中地址和对应延迟
                            p_rd_addr <= rd_queue[sel_idx];
                            p_cnt     <= hit_found
                                         ? LAT_BITS'(LAT_HIT)
                                         : LAT_BITS'(LAT_MISS);

                            // 若选中项不在队头，将队头填入选中项槽位（填洞）
                            if (sel_idx != head_idx)
                                rd_queue[sel_idx] <= rd_queue[head_idx];
                        end
                        rd_head    <= rd_head + 1'b1;
                        port_state <= P_READ_WAIT;

                    end else if (!wr_empty) begin
                        begin : fcfs_wr
                            logic [WQ_PTR_BITS-1:0] cnt;
                            int   head_idx, sel_idx;
                            logic hit_found;

                            cnt       = wr_tail - wr_head;
                            head_idx  = int'(wr_head[WQ_IDX_BITS-1:0]);
                            sel_idx   = head_idx;
                            hit_found = 1'b0;

                            for (int i = 0; i < WR_QUEUE_DEPTH; i++) begin
                                if (i < int'(cnt) && !hit_found) begin
                                    int idx;
                                    idx = (head_idx + i) & (WR_QUEUE_DEPTH - 1);
                                    if (bank_hit(wr_queue[idx].addr)) begin
                                        sel_idx   = idx;
                                        hit_found = 1'b1;
                                    end
                                end
                            end

                            p_wr_entry <= wr_queue[sel_idx];
                            p_cnt      <= hit_found
                                          ? LAT_BITS'(LAT_HIT)
                                          : LAT_BITS'(LAT_MISS);

                            if (sel_idx != head_idx)
                                wr_queue[sel_idx] <= wr_queue[head_idx];
                        end
                        wr_head    <= wr_head + 1'b1;
                        port_state <= P_WRITE_WAIT;
                    end
                end

                // 读延迟倒计时，结束后读 mem[] 并做写读转发
                P_READ_WAIT: begin
                    if (p_cnt == '0) begin
                        // -------------------------------------------------------
                        // 写读转发（Write-to-Read Forwarding）
                        // wr_queue 中可能有未落地到 mem[] 的写项，若地址匹配则
                        // 逐字节覆盖 mem[] 基础数据，保证读到最新值。
                        // 扫描顺序：从最老（wr_head）到最新（wr_tail-1），
                        // 后扫到的更新写入覆盖前面的，自然实现"最新写优先"。
                        // -------------------------------------------------------
                        begin : rd_fwd
                            logic [127:0]           fwd;
                            logic [WQ_PTR_BITS-1:0] cnt;
                            int                     qidx;

                            fwd = {mem[p_rd_addr[WADDR_BITS+2:2] + 3],
                                   mem[p_rd_addr[WADDR_BITS+2:2] + 2],
                                   mem[p_rd_addr[WADDR_BITS+2:2] + 1],
                                   mem[p_rd_addr[WADDR_BITS+2:2]]};

                            cnt = wr_tail - wr_head;
                            for (int i = 0; i < WR_QUEUE_DEPTH; i++) begin
                                if (i < int'(cnt)) begin
                                    qidx = (int'(wr_head[WQ_IDX_BITS-1:0]) + i)
                                           & (WR_QUEUE_DEPTH - 1);
                                    if (wr_queue[qidx].addr[ADDR_WIDTH-1:4] ==
                                            p_rd_addr[ADDR_WIDTH-1:4]) begin
                                        for (int b = 0; b < 16; b++) begin
                                            if (wr_queue[qidx].strb[b])
                                                fwd[b*8 +: 8] =
                                                    wr_queue[qidx].data[b*8 +: 8];
                                        end
                                    end
                                end
                            end

                            axi_rdata <= fwd;
                        end
                        axi_rvalid <= 1'b1;
                        axi_rresp  <= 2'b00;
                        // 更新对应 bank 的行缓冲状态
                        bank_open_row [get_bank(p_rd_addr)] <= p_rd_addr[ADDR_WIDTH-1:ROW_SHIFT];
                        bank_row_valid[get_bank(p_rd_addr)] <= 1'b1;
                        port_state <= P_READ_RESP;
                    end else begin
                        p_cnt <= p_cnt - 1'b1;
                    end
                end

                // 等待主机接收读数据
                P_READ_RESP: begin
                    if (axi_rready) begin
                        axi_rvalid <= 1'b0;
                        port_state <= P_IDLE;
                    end
                end

                // 写延迟倒计时，结束后写 mem[]（带字节使能）
                P_WRITE_WAIT: begin
                    if (p_cnt == '0) begin
                        for (int b = 0; b < 4; b++) begin
                            if (p_wr_entry.strb[b])
                                mem[p_wr_entry.addr[WADDR_BITS+2:2]][b*8 +: 8]
                                    <= p_wr_entry.data[b*8 +: 8];
                        end
                        for (int b = 0; b < 4; b++) begin
                            if (p_wr_entry.strb[4+b])
                                mem[p_wr_entry.addr[WADDR_BITS+2:2] + 1][b*8 +: 8]
                                    <= p_wr_entry.data[(4+b)*8 +: 8];
                        end
                        for (int b = 0; b < 4; b++) begin
                            if (p_wr_entry.strb[8+b])
                                mem[p_wr_entry.addr[WADDR_BITS+2:2] + 2][b*8 +: 8]
                                    <= p_wr_entry.data[(8+b)*8 +: 8];
                        end
                        for (int b = 0; b < 4; b++) begin
                            if (p_wr_entry.strb[12+b])
                                mem[p_wr_entry.addr[WADDR_BITS+2:2] + 3][b*8 +: 8]
                                    <= p_wr_entry.data[(12+b)*8 +: 8];
                        end
                        // 更新对应 bank 的行缓冲状态
                        bank_open_row [get_bank(p_wr_entry.addr)] <= p_wr_entry.addr[ADDR_WIDTH-1:ROW_SHIFT];
                        bank_row_valid[get_bank(p_wr_entry.addr)] <= 1'b1;
                        port_state <= P_IDLE;
                    end else begin
                        p_cnt <= p_cnt - 1'b1;
                    end
                end

                default: port_state <= P_IDLE;
            endcase
        end
    end

    // ========================================================================
    // Helper task（保持向后兼容）
    // ========================================================================
    task load_mem(input logic [31:0] prog_data[], input int prog_size);
        int i;
        for (i = 0; i < prog_size && i < MEM_SIZE; i++)
            mem[i] = prog_data[i];
    endtask

endmodule
