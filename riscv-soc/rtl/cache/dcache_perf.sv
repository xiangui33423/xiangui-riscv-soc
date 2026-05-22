// ============================================================================
// RV64 Performance Data Cache
// ----------------------------------------------------------------------------
// Features:
//   - Write-back
//   - Write-allocate
//   - Dirty victim write buffer
//   - MMIO bypass (0x60xx_xxxx)
//
// CPU-side protocol matches the RV64 LSU wrapper used by this project:
//   - reads return a full 128-bit aligned line
//   - writes provide shifted 128-bit store data plus byte strobes
//   - only one foreground transaction is active at a time
//
// Memory-side protocol is AXI-lite-like, 128-bit wide, one-beat per cache line.
// ============================================================================

module dcache_perf #(
    parameter int CACHE_SIZE = 4096,
    parameter int WAYS       = 2,
    parameter int LINE_SIZE  = 16,
    parameter int WB_DEPTH   = 4
) (
    input  logic         clk,
    input  logic         rst_n,

    // CPU side - Read
    input  logic [63:0]  cpu_araddr,
    input  logic         cpu_arvalid,
    output logic         cpu_arready,
    output logic [127:0] cpu_rdata,
    output logic         cpu_rvalid,
    input  logic         cpu_rready,

    // CPU side - Write
    input  logic [63:0]  cpu_awaddr,
    input  logic         cpu_awvalid,
    input  logic         cpu_aw_is_sc,
    output logic         cpu_awready,
    input  logic [127:0] cpu_wdata,
    input  logic [15:0]  cpu_wstrb,
    input  logic         cpu_wvalid,
    output logic         cpu_wready,
    output logic         cpu_bvalid,
    input  logic         cpu_bready,

    // Memory side - Read
    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,

    // Memory side - Write
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
    output logic         mem_aw_is_sc,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready,

    input  logic         inv_valid,
    input  logic [63:0]  inv_addr,
    output logic         inv_ready
);

    localparam int LINE_BYTES = LINE_SIZE;
    localparam int ENTRIES    = (CACHE_SIZE < LINE_BYTES) ? 1 : (CACHE_SIZE / LINE_BYTES);
    localparam int NUM_SETS   = (ENTRIES < WAYS) ? 1 : (ENTRIES / WAYS);
    localparam int INDEX_BITS = (NUM_SETS > 1) ? $clog2(NUM_SETS) : 1;
    localparam int WAY_BITS   = (WAYS > 1) ? $clog2(WAYS) : 1;
    localparam int TAG_BITS   = 60 - INDEX_BITS; // line key = addr[63:4]
    localparam int WB_BITS    = (WB_DEPTH > 1) ? $clog2(WB_DEPTH) : 1;

    typedef enum logic [3:0] {
        ST_IDLE,
        ST_WAIT_RES,
        ST_REFILL_REQ,
        ST_REFILL_WAIT,
        ST_MMIO_R_REQ,
        ST_MMIO_R_WAIT,
        ST_MMIO_W_AW,
        ST_MMIO_W_W,
        ST_MMIO_W_B
    } state_e;

    typedef enum logic [1:0] {
        WB_IDLE,
        WB_AW,
        WB_W,
        WB_B
    } wb_state_e;

    state_e    state;
    wb_state_e wb_state;

    logic [TAG_BITS-1:0] tag_array   [0:WAYS-1][0:NUM_SETS-1];
    logic                valid_array [0:WAYS-1][0:NUM_SETS-1];
    logic                dirty_array [0:WAYS-1][0:NUM_SETS-1];
    logic [127:0]        data_array  [0:WAYS-1][0:NUM_SETS-1];
    logic [WAY_BITS-1:0] replace_way [0:NUM_SETS-1];

    logic [63:0]   wb_addr [0:WB_DEPTH-1];
    logic [127:0]  wb_data [0:WB_DEPTH-1];
    logic [WB_BITS:0] wb_head, wb_tail;

    logic [63:0]   req_addr_reg;
    logic [127:0]  req_wdata_reg;
    logic [15:0]   req_wstrb_reg;
    logic          req_is_write_reg;
    logic          req_is_sc_reg;
    logic          req_is_mmio_reg;
    logic          req_is_coherent_reg;
    logic [WAY_BITS-1:0] victim_way_reg;

    logic [63:0] req_addr_cur;
    logic        req_addr_cur_valid;
    logic [63:0] conflict_addr;
    logic [59:0] req_line_key;
    logic [INDEX_BITS-1:0] req_index;
    logic [TAG_BITS-1:0] req_tag;
    logic req_mmio;
    logic req_uncached;
    logic req_coherent;
    logic req_bypass;

    logic [WAYS-1:0] req_way_hit;
    logic            req_hit;
    logic            req_hit_eff;
    logic [WAY_BITS-1:0] hit_way;
    logic [WAY_BITS-1:0] victim_way;
    logic victim_valid;
    logic victim_dirty;
    logic [63:0] victim_addr;
    logic [127:0] merged_line;

    logic wb_full, wb_empty;
    logic wb_conflict;
    logic wb_can_enqueue;
    logic [WB_BITS-1:0] wb_head_idx, wb_tail_idx;
    logic [59:0] inv_line_key;
    logic [INDEX_BITS-1:0] inv_index;
    logic [TAG_BITS-1:0] inv_tag;
    logic [WAYS-1:0] inv_way_hit;
    logic inv_accept;
    logic inv_matches_req;
    logic inv_matches_refill;
    logic req_inv_replay_reg;

    integer i, w, s;

    function automatic [127:0] merge_line(
        input [127:0] old_line,
        input [127:0] new_line,
        input [15:0]  strb
    );
        integer b;
        begin
            merge_line = old_line;
            for (b = 0; b < 16; b = b + 1)
                if (strb[b])
                    merge_line[b*8 +: 8] = new_line[b*8 +: 8];
        end
    endfunction

    function automatic [WAY_BITS-1:0] next_way(input [WAY_BITS-1:0] way);
        begin
            next_way = way + {{(WAY_BITS-1){1'b0}}, 1'b1};
        end
    endfunction

    assign req_addr_cur_valid = (state != ST_IDLE) ? 1'b1 : (cpu_arvalid || (cpu_awvalid && cpu_wvalid));
    assign req_addr_cur  = (state == ST_IDLE)
                           ? (cpu_arvalid ? cpu_araddr : ((cpu_awvalid && cpu_wvalid) ? cpu_awaddr : 64'h0))
                           : req_addr_reg;
    assign conflict_addr = (state == ST_IDLE) ? req_addr_cur : req_addr_reg;
    assign req_line_key  = req_addr_cur[63:4];
    assign req_index     = req_line_key[INDEX_BITS-1:0];
    assign req_tag       = req_line_key[59:INDEX_BITS];
    assign req_mmio      = req_addr_cur_valid && (req_addr_cur[31:24] == 8'h60);
    assign req_uncached  = req_addr_cur_valid &&
                           (req_addr_cur >= 64'h0000_0000_800F_0000) &&
                           (req_addr_cur <  64'h0000_0000_8010_0000);
    assign req_coherent  = req_addr_cur_valid &&
                           (((req_addr_cur >= 64'h0000_0000_800E_0000) &&
                             (req_addr_cur <  64'h0000_0000_800F_0000)) ||
                            ((req_addr_cur >= 64'h0000_0000_000E_0000) &&
                             (req_addr_cur <  64'h0000_0000_000F_0000)));
    assign req_bypass    = req_mmio || req_uncached;
    assign inv_line_key  = inv_addr[63:4];
    assign inv_index     = inv_line_key[INDEX_BITS-1:0];
    assign inv_tag       = inv_line_key[59:INDEX_BITS];
    assign inv_accept    = inv_valid && inv_ready;

    always_comb begin
        req_way_hit = '0;
        for (int way = 0; way < WAYS; way = way + 1) begin
            if (valid_array[way][req_index] && (tag_array[way][req_index] == req_tag))
                req_way_hit[way] = 1'b1;
        end
    end
    assign req_hit = |req_way_hit;
    always_comb begin
        inv_way_hit = '0;
        for (int way = 0; way < WAYS; way = way + 1) begin
            if (valid_array[way][inv_index] && (tag_array[way][inv_index] == inv_tag))
                inv_way_hit[way] = 1'b1;
        end
    end
    assign inv_matches_req = inv_accept && req_addr_cur_valid && (inv_line_key == req_line_key);
    assign inv_matches_refill = inv_accept && (state == ST_REFILL_WAIT) && (inv_line_key == req_line_key);
    assign req_hit_eff     = req_hit && !inv_matches_req;

    always_comb begin
        hit_way = '0;
        for (int way = 0; way < WAYS; way = way + 1)
            if (req_way_hit[way])
                hit_way = WAY_BITS'(way);
    end

    always_comb begin
        victim_way = replace_way[req_index];
        for (int way = 0; way < WAYS; way = way + 1) begin
            if (!valid_array[way][req_index])
                victim_way = WAY_BITS'(way);
        end
    end

    assign victim_valid = valid_array[victim_way][req_index];
    assign victim_dirty = victim_valid && dirty_array[victim_way][req_index];
    assign victim_addr  = {tag_array[victim_way][req_index], req_index, 4'b0};

    assign merged_line = merge_line(
        req_hit_eff ? data_array[hit_way][req_index] : mem_rdata,
        (state == ST_IDLE) ? cpu_wdata : req_wdata_reg,
        (state == ST_IDLE) ? cpu_wstrb : req_wstrb_reg
    );

    assign wb_head_idx = wb_head[WB_BITS-1:0];
    assign wb_tail_idx = wb_tail[WB_BITS-1:0];
    assign wb_full     = (wb_head[WB_BITS] != wb_tail[WB_BITS]) && (wb_head_idx == wb_tail_idx);
    assign wb_empty    = (wb_head == wb_tail);
    assign wb_can_enqueue = !victim_dirty || !wb_full;

    always_comb begin
        wb_conflict = 1'b0;
        for (int k = 0; k < WB_DEPTH; k = k + 1) begin
            int idx;
            logic [WB_BITS:0] used;
            used = wb_tail - wb_head;
            idx = (int'(wb_head_idx) + k) & (WB_DEPTH - 1);
            if (k < int'(used) && wb_addr[idx][63:4] == conflict_addr[63:4])
                wb_conflict = 1'b1;
        end
    end

    assign cpu_arready = 1'b1;
    assign cpu_awready = 1'b1;
    assign cpu_wready  = 1'b1;
    // Allow peer invalidations while this cache is servicing the write-through
    // lower-level transaction for a completed local store. During ST_MMIO_W_* /
    // ST_MMIO_R_* the active operation no longer depends on a resident cache
    // line staying valid, so accepting an invalidate is safe and avoids
    // deadlock when two harts both perform stores while the shared L3 waits
    // for the peer invalidate handshake.
    //
    // Keep invalidations blocked only while the victim writeback machinery is
    // active (`wb_state != WB_IDLE`), because a stale dirty victim still
    // sitting in the writeback queue must not race with a peer writer.
    assign inv_ready   = (wb_state == WB_IDLE) &&
                         ((state == ST_IDLE) ||
                          (state == ST_WAIT_RES) ||
                          (state == ST_REFILL_REQ) ||
                          (state == ST_REFILL_WAIT) ||
                          (state == ST_MMIO_R_REQ) ||
                          (state == ST_MMIO_R_WAIT) ||
                          (state == ST_MMIO_W_AW) ||
                          (state == ST_MMIO_W_W) ||
                          (state == ST_MMIO_W_B));

    assign cpu_rdata  = (state == ST_IDLE && req_hit_eff && !req_bypass && cpu_arvalid)
                        ? data_array[hit_way][req_index]
                        : mem_rdata;
    assign cpu_rvalid = (state == ST_IDLE && cpu_arvalid && req_hit_eff && !req_bypass) ||
                        (state == ST_REFILL_WAIT && mem_rvalid && !req_is_write_reg) ||
                        (state == ST_MMIO_R_WAIT && mem_rvalid);
    assign cpu_bvalid = (state == ST_MMIO_W_B && mem_bvalid);

    assign mem_rready = (state == ST_REFILL_WAIT) || (state == ST_MMIO_R_WAIT);

    assign mem_arvalid = (state == ST_REFILL_REQ) || (state == ST_MMIO_R_REQ);
    assign mem_araddr  = (state == ST_MMIO_R_REQ)
                         ? req_addr_reg
                         : {req_addr_reg[63:4], 4'b0};

    assign mem_awvalid = (state == ST_MMIO_W_AW) || (wb_state == WB_AW);
    assign mem_aw_is_sc = req_is_sc_reg &&
                          ((state == ST_MMIO_W_AW) ||
                           (state == ST_MMIO_W_W) ||
                           (state == ST_MMIO_W_B));
    assign mem_awaddr  = (state == ST_MMIO_W_AW) ? req_addr_reg : wb_addr[wb_head_idx];

    assign mem_wvalid  = (state == ST_MMIO_W_W) || (wb_state == WB_W);
    assign mem_wdata   = (state == ST_MMIO_W_W) ? req_wdata_reg : wb_data[wb_head_idx];
    assign mem_wstrb   = (state == ST_MMIO_W_W) ? req_wstrb_reg : 16'hFFFF;

    assign mem_bready  = (state == ST_MMIO_W_B) || (wb_state == WB_B);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            req_addr_reg <= '0;
            req_wdata_reg <= '0;
            req_wstrb_reg <= '0;
            req_is_write_reg <= 1'b0;
            req_is_sc_reg <= 1'b0;
            req_is_mmio_reg  <= 1'b0;
            req_is_coherent_reg <= 1'b0;
            req_inv_replay_reg <= 1'b0;
            victim_way_reg   <= '0;
            for (s = 0; s < NUM_SETS; s = s + 1) begin
                replace_way[s] <= '0;
                for (w = 0; w < WAYS; w = w + 1) begin
                    tag_array[w][s]   <= '0;
                    valid_array[w][s] <= 1'b0;
                    dirty_array[w][s] <= 1'b0;
                    data_array[w][s]  <= '0;
                end
            end
            wb_head <= '0;
            wb_tail <= '0;
        end else begin
            if (inv_accept) begin
                for (i = 0; i < WAYS; i = i + 1) begin
                    if (inv_way_hit[i]) begin
                        valid_array[i][inv_index] <= 1'b0;
                        dirty_array[i][inv_index] <= 1'b0;
                    end
                end
                if ((state == ST_REFILL_WAIT) && (inv_line_key == req_line_key))
                    req_inv_replay_reg <= 1'b1;
            end

            case (state)
                ST_IDLE: begin
                    if (cpu_arvalid) begin
                        if (!req_bypass && req_hit_eff) begin
                            if (WAYS > 1)
                                replace_way[req_index] <= next_way(hit_way);
                        end else begin
                            req_addr_reg     <= cpu_araddr;
                            req_wdata_reg    <= '0;
                            req_wstrb_reg    <= '0;
                            req_is_write_reg <= 1'b0;
                            req_is_sc_reg    <= 1'b0;
                            req_is_mmio_reg  <= req_bypass;
                            req_is_coherent_reg <= req_coherent;
                            req_inv_replay_reg <= 1'b0;
                            victim_way_reg   <= victim_way;
                            if (req_bypass)
                                state <= ST_MMIO_R_REQ;
                            else if (wb_conflict || !wb_can_enqueue)
                                state <= ST_WAIT_RES;
                            else begin
                                if (victim_dirty) begin
                                    wb_addr[wb_tail_idx] <= victim_addr;
                                    wb_data[wb_tail_idx] <= data_array[victim_way][req_index];
                                    wb_tail <= wb_tail + 1'b1;
                                end
                                state <= ST_REFILL_REQ;
                            end
                        end
                    end else if (cpu_awvalid && cpu_wvalid) begin
                        if (!req_bypass && req_hit_eff) begin
                            data_array[hit_way][req_index]  <= merged_line;
                            dirty_array[hit_way][req_index] <= 1'b0;
                            if (WAYS > 1)
                                replace_way[req_index] <= next_way(hit_way);
                            req_addr_reg     <= cpu_awaddr;
                            req_wdata_reg    <= cpu_wdata;
                            req_wstrb_reg    <= cpu_wstrb;
                            req_is_write_reg <= 1'b1;
                            req_is_sc_reg    <= cpu_aw_is_sc;
                            req_is_mmio_reg  <= 1'b0;
                            req_is_coherent_reg <= req_coherent;
                            req_inv_replay_reg <= 1'b0;
                            state <= ST_MMIO_W_AW;
                        end else begin
                            req_addr_reg     <= cpu_awaddr;
                            req_wdata_reg    <= cpu_wdata;
                            req_wstrb_reg    <= cpu_wstrb;
                            req_is_write_reg <= 1'b1;
                            req_is_sc_reg    <= cpu_aw_is_sc;
                            req_is_mmio_reg  <= req_bypass;
                            req_is_coherent_reg <= req_coherent;
                            req_inv_replay_reg <= 1'b0;
                            victim_way_reg   <= victim_way;
                            if (req_bypass)
                                state <= ST_MMIO_W_AW;
                            else if (wb_conflict || !wb_can_enqueue)
                                state <= ST_WAIT_RES;
                            else begin
                                if (victim_dirty) begin
                                    wb_addr[wb_tail_idx] <= victim_addr;
                                    wb_data[wb_tail_idx] <= data_array[victim_way][req_index];
                                    wb_tail <= wb_tail + 1'b1;
                                end
                                state <= ST_REFILL_REQ;
                            end
                        end
                    end
                end

                ST_WAIT_RES: begin
                    victim_way_reg <= victim_way;
                    if (!wb_conflict && wb_can_enqueue) begin
                        if (victim_dirty) begin
                            wb_addr[wb_tail_idx] <= victim_addr;
                            wb_data[wb_tail_idx] <= data_array[victim_way][req_index];
                            wb_tail <= wb_tail + 1'b1;
                        end
                        state <= ST_REFILL_REQ;
                    end
                end

                ST_REFILL_REQ: begin
                    if (mem_arready)
                        state <= ST_REFILL_WAIT;
                end

                ST_REFILL_WAIT: begin
                    if (mem_rvalid) begin
                        if (req_inv_replay_reg || inv_matches_refill) begin
                            req_inv_replay_reg <= 1'b0;
                            state <= ST_REFILL_REQ;
                        end else begin
                            data_array[victim_way_reg][req_index]  <= req_is_write_reg ? merge_line(mem_rdata, req_wdata_reg, req_wstrb_reg) : mem_rdata;
                            tag_array[victim_way_reg][req_index]   <= req_tag;
                            valid_array[victim_way_reg][req_index] <= 1'b1;
                            dirty_array[victim_way_reg][req_index] <= 1'b0;
                            if (WAYS > 1)
                                replace_way[req_index] <= next_way(victim_way_reg);
                            if (req_is_write_reg)
                                state <= ST_MMIO_W_AW;
                            else
                                state <= ST_IDLE;
                        end
                    end
                end

                ST_MMIO_R_REQ: begin
                    if (mem_arready)
                        state <= ST_MMIO_R_WAIT;
                end

                ST_MMIO_R_WAIT: begin
                    if (mem_rvalid)
                        state <= ST_IDLE;
                end

                ST_MMIO_W_AW: begin
                    if (mem_awready)
                        state <= ST_MMIO_W_W;
                end

                ST_MMIO_W_W: begin
                    if (mem_wready)
                        state <= ST_MMIO_W_B;
                end

                ST_MMIO_W_B: begin
                    if (mem_bvalid)
                        state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wb_state <= WB_IDLE;
        end else begin
            case (wb_state)
                WB_IDLE: begin
                    if ((state != ST_MMIO_W_AW) && (state != ST_MMIO_W_W) && (state != ST_MMIO_W_B) && !wb_empty)
                        wb_state <= WB_AW;
                end
                WB_AW: begin
                    if (mem_awready)
                        wb_state <= WB_W;
                end
                WB_W: begin
                    if (mem_wready)
                        wb_state <= WB_B;
                end
                WB_B: begin
                    if (mem_bvalid) begin
                        wb_head  <= wb_head + 1'b1;
                        wb_state <= WB_IDLE;
                    end
                end
                default: wb_state <= WB_IDLE;
            endcase
        end
    end

endmodule
