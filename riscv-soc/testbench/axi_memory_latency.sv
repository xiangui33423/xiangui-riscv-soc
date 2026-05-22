// ============================================================================
// AXI-Lite-like 128-bit memory model with finite latency and posted writes.
// ----------------------------------------------------------------------------
// iverilog-friendly simplified version:
//   - separate read / write channels
//   - finite hit/miss latency derived from DDR-style timing parameters
//   - posted writes: BVALID returns once write enters queue
//   - write-to-read forwarding from queued writes
//   - simple bank/open-row model for hit/miss timing
// ============================================================================

module axi_memory_latency #(
    parameter int ADDR_WIDTH     = 32,
    parameter int MEM_SIZE       = 1024,        // number of 32-bit words
    parameter int CLK_PERIOD_NS  = 10,
    parameter int T_CL_NS        = 14,
    parameter int T_RCD_NS       = 14,
    parameter int T_RP_NS        = 14,
    parameter int T_RAS_NS       = 35,
    parameter int T_WR_NS        = 15,
    parameter int T_CTRL_NS      = 30,
    parameter int NUM_BANKS      = 4,
    parameter int WR_QUEUE_DEPTH = 8
) (
    input  logic                  clk,
    input  logic                  rst_n,

    input  logic [ADDR_WIDTH-1:0] axi_araddr,
    input  logic [2:0]            axi_arprot,
    input  logic                  axi_arvalid,
    output logic                  axi_arready,

    output logic [127:0]          axi_rdata,
    output logic [1:0]            axi_rresp,
    output logic                  axi_rvalid,
    input  logic                  axi_rready,

    input  logic [ADDR_WIDTH-1:0] axi_awaddr,
    input  logic [2:0]            axi_awprot,
    input  logic                  axi_awvalid,
    output logic                  axi_awready,

    input  logic [127:0]          axi_wdata,
    input  logic [15:0]           axi_wstrb,
    input  logic                  axi_wvalid,
    output logic                  axi_wready,

    output logic [1:0]            axi_bresp,
    output logic                  axi_bvalid,
    input  logic                  axi_bready
);

    localparam int T_CL   = (T_CL_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RCD  = (T_RCD_NS  + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RP   = (T_RP_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_RAS  = (T_RAS_NS  + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_WR   = (T_WR_NS   + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;
    localparam int T_CTRL = (T_CTRL_NS + CLK_PERIOD_NS - 1) / CLK_PERIOD_NS;

    localparam int T_RAS_EXTRA = (T_RAS > T_RCD + T_CL) ? (T_RAS - T_RCD - T_CL) : 0;
    localparam int LAT_HIT     = T_CTRL + T_CL;
    localparam int LAT_MISS    = T_CTRL + T_RAS_EXTRA + T_RP + T_RCD + T_CL;
    localparam int LAT_BITS    = $clog2(LAT_MISS + T_WR + 4);

    localparam int COL_SHIFT   = 4;
    localparam int BANK_BITS   = (NUM_BANKS > 1) ? $clog2(NUM_BANKS) : 1;
    localparam int ROW_SHIFT   = COL_SHIFT + BANK_BITS;
    localparam int WQ_BITS     = (WR_QUEUE_DEPTH > 1) ? $clog2(WR_QUEUE_DEPTH) : 1;

    logic [31:0] mem [0:MEM_SIZE-1];

    logic [ADDR_WIDTH-1:ROW_SHIFT] bank_open_row [0:NUM_BANKS-1];
    logic                          bank_row_valid[0:NUM_BANKS-1];

    logic                  rd_busy;
    logic [ADDR_WIDTH-1:0] rd_addr;
    logic [LAT_BITS-1:0]   rd_cnt;

    logic                  wr_addr_valid;
    logic [ADDR_WIDTH-1:0] wr_addr_hold;

    logic [ADDR_WIDTH-1:0] wq_addr [0:WR_QUEUE_DEPTH-1];
    logic [127:0]          wq_data [0:WR_QUEUE_DEPTH-1];
    logic [15:0]           wq_strb [0:WR_QUEUE_DEPTH-1];
    logic [LAT_BITS-1:0]   wq_cnt  [0:WR_QUEUE_DEPTH-1];
    logic                  wq_valid[0:WR_QUEUE_DEPTH-1];
    logic [WQ_BITS-1:0]    wq_head;
    logic [WQ_BITS-1:0]    wq_tail;
    integer                wq_count;
    logic                  wq_enqueue_fire;
    logic                  wq_commit_fire;
    logic                  wq_head_countdown_fire;
    logic [WQ_BITS-1:0]    wq_enqueue_idx;
    logic [WQ_BITS-1:0]    wq_commit_idx;

    integer i;

    function automatic integer get_bank(input logic [ADDR_WIDTH-1:0] addr);
        begin
            get_bank = int'(addr[ROW_SHIFT-1:COL_SHIFT]);
        end
    endfunction

    function automatic logic row_hit(input logic [ADDR_WIDTH-1:0] addr);
        integer b;
        begin
            b = get_bank(addr);
            row_hit = bank_row_valid[b] && (bank_open_row[b] == addr[ADDR_WIDTH-1:ROW_SHIFT]);
        end
    endfunction

    function automatic [LAT_BITS-1:0] access_latency(input logic [ADDR_WIDTH-1:0] addr);
        begin
            access_latency = row_hit(addr) ? LAT_BITS'(LAT_HIT) : LAT_BITS'(LAT_MISS + T_WR);
        end
    endfunction

    task automatic commit_write(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [127:0]          data,
        input logic [15:0]           strb
    );
        integer word_index;
        integer b;
        begin
            word_index = int'(addr[ADDR_WIDTH-1:2]);
            for (b = 0; b < 16; b = b + 1) begin
                if (strb[b] && (word_index + (b / 4) < MEM_SIZE)) begin
                    mem[word_index + (b / 4)][(b % 4) * 8 +: 8] = data[b*8 +: 8];
                end
            end
            bank_open_row [get_bank(addr)] = addr[ADDR_WIDTH-1:ROW_SHIFT];
            bank_row_valid[get_bank(addr)] = 1'b1;
        end
    endtask

    function automatic [127:0] build_read_data(input logic [ADDR_WIDTH-1:0] addr);
        reg [127:0] data_q;
        integer word_index;
        integer n;
        integer idx;
        begin
            word_index = int'(addr[ADDR_WIDTH-1:2]);
            data_q = 128'h0;
            for (n = 0; n < 4; n = n + 1) begin
                if ((word_index + n) < MEM_SIZE)
                    data_q[n*32 +: 32] = mem[word_index + n];
            end

            for (n = 0; n < wq_count; n = n + 1) begin
                idx = (wq_head + n) & (WR_QUEUE_DEPTH - 1);
                if (wq_valid[idx] && (wq_addr[idx][ADDR_WIDTH-1:4] == addr[ADDR_WIDTH-1:4])) begin
                    integer b;
                    for (b = 0; b < 16; b = b + 1)
                        if (wq_strb[idx][b])
                            data_q[b*8 +: 8] = wq_data[idx][b*8 +: 8];
                end
            end

            build_read_data = data_q;
        end
    endfunction

    assign axi_arready = !rd_busy && !axi_rvalid;
    assign axi_awready = !wr_addr_valid && (wq_count < WR_QUEUE_DEPTH);
    assign axi_wready  = wr_addr_valid && (wq_count < WR_QUEUE_DEPTH);
    assign axi_rresp   = 2'b00;
    assign axi_bresp   = 2'b00;

    assign wq_enqueue_fire        = wr_addr_valid && axi_wvalid && (wq_count < WR_QUEUE_DEPTH);
    assign wq_commit_fire         = (wq_count > 0) && wq_valid[wq_head] && (wq_cnt[wq_head] == '0);
    assign wq_head_countdown_fire = (wq_count > 0) && wq_valid[wq_head] && (wq_cnt[wq_head] != '0);
    assign wq_enqueue_idx         = wq_tail;
    assign wq_commit_idx          = wq_head;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_busy       <= 1'b0;
            rd_addr       <= '0;
            rd_cnt        <= '0;
            axi_rdata     <= '0;
            axi_rvalid    <= 1'b0;
            wr_addr_valid <= 1'b0;
            wr_addr_hold  <= '0;
            axi_bvalid    <= 1'b0;
            wq_head       <= '0;
            wq_tail       <= '0;
            wq_count      <= 0;
            for (i = 0; i < WR_QUEUE_DEPTH; i = i + 1) begin
                wq_addr[i]  <= '0;
                wq_data[i]  <= '0;
                wq_strb[i]  <= '0;
                wq_cnt[i]   <= '0;
                wq_valid[i] <= 1'b0;
            end
            for (i = 0; i < NUM_BANKS; i = i + 1) begin
                bank_open_row[i]  <= '0;
                bank_row_valid[i] <= 1'b0;
            end
        end else begin
            // -----------------------------
            // Read request / response path
            // -----------------------------
            if (!rd_busy && !axi_rvalid && axi_arvalid) begin
                rd_busy <= 1'b1;
                rd_addr <= axi_araddr;
                rd_cnt  <= access_latency(axi_araddr);
            end else if (rd_busy) begin
                if (rd_cnt == '0) begin
                    axi_rdata  <= build_read_data(rd_addr);
                    axi_rvalid <= 1'b1;
                    rd_busy    <= 1'b0;
                    bank_open_row [get_bank(rd_addr)]  <= rd_addr[ADDR_WIDTH-1:ROW_SHIFT];
                    bank_row_valid[get_bank(rd_addr)]  <= 1'b1;
                end else begin
                    rd_cnt <= rd_cnt - 1'b1;
                end
            end else if (axi_rvalid && axi_rready) begin
                axi_rvalid <= 1'b0;
            end

            // -----------------------------
            // Posted write accept path
            // -----------------------------
            if (!wr_addr_valid && axi_awvalid && (wq_count < WR_QUEUE_DEPTH)) begin
                wr_addr_valid <= 1'b1;
                wr_addr_hold  <= axi_awaddr;
            end

            if (wq_enqueue_fire) begin
                wq_addr [wq_enqueue_idx] <= wr_addr_hold;
                wq_data [wq_enqueue_idx] <= axi_wdata;
                wq_strb [wq_enqueue_idx] <= axi_wstrb;
                wq_cnt  [wq_enqueue_idx] <= access_latency(wr_addr_hold);
                wq_valid[wq_enqueue_idx] <= 1'b1;
                wr_addr_valid <= 1'b0;
                axi_bvalid <= 1'b1;
            end

            if (axi_bvalid && axi_bready)
                axi_bvalid <= 1'b0;

            // -----------------------------
            // Background write commit engine
            // -----------------------------
            if (wq_commit_fire) begin
                commit_write(wq_addr[wq_commit_idx], wq_data[wq_commit_idx], wq_strb[wq_commit_idx]);
                wq_valid[wq_commit_idx] <= 1'b0;
            end else if (wq_head_countdown_fire) begin
                wq_cnt[wq_commit_idx] <= wq_cnt[wq_commit_idx] - 1'b1;
            end

            if (wq_enqueue_fire)
                wq_tail <= (wq_tail + 1) & (WR_QUEUE_DEPTH - 1);

            if (wq_commit_fire)
                wq_head <= (wq_head + 1) & (WR_QUEUE_DEPTH - 1);

            case ({wq_enqueue_fire, wq_commit_fire})
                2'b10: wq_count <= wq_count + 1;
                2'b01: wq_count <= wq_count - 1;
                default: begin end
            endcase
        end
    end

endmodule
