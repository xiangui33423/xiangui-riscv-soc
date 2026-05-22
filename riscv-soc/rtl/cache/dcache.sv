// ============================================================================
// DCache - Write-Back, No-Write-Allocate on Write Miss
//          with Write Buffer for background dirty-line eviction (dual-FSM)
// ============================================================================
// Description: Read-write data cache.
//   - Write hit:  write-back (update cache, mark dirty)
//   - Write miss: no-allocate — push single word directly to write buffer,
//                 skip refill. Avoids refill latency for write-only data.
//   - Read miss:  write-allocate (fetch cacheline). Stalls if write buffer
//                 has a pending single-word entry to the same cacheline
//                 (coherency: drain conflict entry first).
//   - Write buffer: WB_DEPTH entries, supports both full-line (dirty eviction)
//                   and single-word (no-allocate write miss) entries.
//
// CPU-side interface: simple req/ack handshake (32-bit data).
// Memory-side interface: AXI4-Lite with 128-bit data bus.
//
// Parameters:
//   CACHE_SIZE : Total cache size in bytes
//   WAYS       : Set-associativity
//   LINE_SIZE  : Cacheline size in bytes, must be multiple of 16
// ============================================================================

module dcache #(
    parameter int CACHE_SIZE = 4096,
    parameter int WAYS       = 2,
    parameter int LINE_SIZE  = 16
) (
    input  logic        clk,
    input  logic        rst_n,

    // CPU-side simple req/ack interface (32-bit)
    input  logic        cpu_req,
    input  logic        cpu_we,
    input  logic [31:0] cpu_addr,
    input  logic [31:0] cpu_wdata,
    input  logic [3:0]  cpu_wstrb,
    output logic [31:0] cpu_rdata,
    output logic        cpu_ack,

    // Memory-side AXI4-Lite interface (128-bit data bus)
    // Read channel
    output logic [31:0]  mem_araddr,
    output logic [2:0]   mem_arprot,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic [1:0]   mem_rresp,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    // Write channel
    output logic [31:0]  mem_awaddr,
    output logic [2:0]   mem_awprot,
    output logic         mem_awvalid,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic [1:0]   mem_bresp,
    input  logic         mem_bvalid,
    output logic         mem_bready
);

    // ========================================================================
    // Local parameters
    // ========================================================================
    localparam int OFFSET_BITS      = $clog2(LINE_SIZE);
    localparam int WORDS_PER_LINE   = LINE_SIZE / 8;
    localparam int WORD_OFFSET_BITS = $clog2(WORDS_PER_LINE);
    localparam int NUM_SETS         = CACHE_SIZE / (WAYS * LINE_SIZE);
    localparam int INDEX_BITS       = $clog2(NUM_SETS);
    localparam int TAG_BITS         = 32 - INDEX_BITS - OFFSET_BITS;
    localparam int WAY_BITS         = (WAYS > 1) ? $clog2(WAYS) : 1;

    localparam int XFERS_PER_LINE = WORDS_PER_LINE / 2;
    localparam int XFER_BITS      = (XFERS_PER_LINE > 1) ? $clog2(XFERS_PER_LINE) : 1;
    localparam logic [XFER_BITS:0] REFILL_LAST = XFERS_PER_LINE - 1;

    localparam int WB_DEPTH    = 2;
    localparam int WB_IDX_BITS = $clog2(WB_DEPTH);

    // ========================================================================
    // CPU FSM
    // ========================================================================
    typedef enum logic [2:0] {
        IDLE,
        READ_LOOKUP,
        READ_DONE,
        WRITE_LOOKUP,
        REFILL_REQ,
        REFILL_DATA
    } cpu_state_e;

    cpu_state_e cpu_state_curr, cpu_state_next;

    // ========================================================================
    // WB FSM
    // ========================================================================
    typedef enum logic [1:0] {
        WB_IDLE,
        WB_DRAIN_ADDR,
        WB_DRAIN_DATA,
        WB_DRAIN_RESP
    } wb_state_e;

    wb_state_e wb_state_curr, wb_state_next;

    // ========================================================================
    // Cache storage arrays (tag/valid/dirty — distributed)
    // ========================================================================
    (* ram_style = "distributed" *) logic [TAG_BITS-1:0] tag_array [WAYS][NUM_SETS];
    logic                valid_array [WAYS][NUM_SETS];
    logic                dirty_array [WAYS][NUM_SETS];
    logic [WAY_BITS-1:0] replace_way [NUM_SETS];

    // ========================================================================
    // BRAM: two 64-bit BRAMs per way (even/odd words)
    // ========================================================================
    localparam int BRAM_AW    = INDEX_BITS + WORD_OFFSET_BITS - 1;
    localparam int BRAM_DEPTH = NUM_SETS * XFERS_PER_LINE;

    logic              bram_we_even    [WAYS];
    logic              bram_we_odd     [WAYS];
    logic [BRAM_AW-1:0] bram_waddr     [WAYS];
    logic [63:0]       bram_wdata_even [WAYS];
    logic [63:0]       bram_wdata_odd  [WAYS];
    logic [BRAM_AW-1:0] bram_raddr;
    logic [63:0]       bram_rdata_even [WAYS];
    logic [63:0]       bram_rdata_odd  [WAYS];

    // Refill write address
    logic [BRAM_AW-1:0] refill_waddr;
    generate
        if (XFERS_PER_LINE == 1)
            assign refill_waddr = evict_index_reg;
        else
            assign refill_waddr = {evict_index_reg, refill_cnt[WORD_OFFSET_BITS-2:0]};
    endgenerate

    // Write-hit BRAM address (avoids zero-width part-select when WORD_OFFSET_BITS==1)
    logic [BRAM_AW-1:0] w_bram_waddr_base;
    generate
        if (WORD_OFFSET_BITS == 1)
            assign w_bram_waddr_base = BRAM_AW'(w_index);
        else
            assign w_bram_waddr_base = BRAM_AW'({w_index, w_word[WORD_OFFSET_BITS-1:1]});
    endgenerate

    // ========================================================================
    // Write buffer
    // ========================================================================
    logic [31:0]            wb_addr    [WB_DEPTH];
    logic [LINE_SIZE*8-1:0] wb_data    [WB_DEPTH];
    logic                   wb_is_line [WB_DEPTH];
    logic [3:0]             wb_wstrb_w [WB_DEPTH];
    logic [WB_IDX_BITS:0]   wb_wptr;
    logic [WB_IDX_BITS:0]   wb_rptr;
    logic                   wb_full;
    logic                   wb_empty;
    logic [XFER_BITS:0]     wb_drain_cnt;

    assign wb_full  = (wb_wptr[WB_IDX_BITS]     != wb_rptr[WB_IDX_BITS]) &&
                      (wb_wptr[WB_IDX_BITS-1:0] == wb_rptr[WB_IDX_BITS-1:0]);
    assign wb_empty = (wb_wptr == wb_rptr);

    logic [WB_IDX_BITS-1:0] wb_rptr_idx;
    assign wb_rptr_idx = wb_rptr[WB_IDX_BITS-1:0];

    // ========================================================================
    // Internal registers (CPU FSM)
    // ========================================================================
    logic [31:0]           miss_addr_reg;
    logic [31:0]           write_addr_reg;
    logic [31:0]           write_data_reg;
    logic [3:0]            write_strb_reg;
    logic [XFER_BITS:0]    refill_cnt;
    logic [INDEX_BITS-1:0] evict_index_reg;
    logic [WAY_BITS-1:0]   evict_way_reg;
    logic                  is_write_miss_reg;

    // Write-hit merged data (computed combinationally in WRITE_LOOKUP)
    logic [63:0] merged;

    // ========================================================================
    // Address decomposition
    // ========================================================================
    logic [TAG_BITS-1:0]         r_tag;
    logic [INDEX_BITS-1:0]       r_index;
    logic [WORD_OFFSET_BITS-1:0] r_word;

    assign r_tag   = miss_addr_reg[31 : INDEX_BITS + OFFSET_BITS];
    assign r_index = miss_addr_reg[INDEX_BITS + OFFSET_BITS - 1 : OFFSET_BITS];
    assign r_word  = miss_addr_reg[OFFSET_BITS - 1 : 3];

    logic [TAG_BITS-1:0]         w_tag;
    logic [INDEX_BITS-1:0]       w_index;
    logic [WORD_OFFSET_BITS-1:0] w_word;

    assign w_tag   = write_addr_reg[31 : INDEX_BITS + OFFSET_BITS];
    assign w_index = write_addr_reg[INDEX_BITS + OFFSET_BITS - 1 : OFFSET_BITS];
    assign w_word  = write_addr_reg[OFFSET_BITS - 1 : 3];

    // ========================================================================
    // Hit detection
    // ========================================================================
    logic [WAYS-1:0]     r_way_hit;
    logic                r_cache_hit;
    logic [WAY_BITS-1:0] r_hit_way;

    always_comb begin
        r_way_hit = '0;
        for (int w = 0; w < WAYS; w++)
            if (valid_array[w][r_index] && tag_array[w][r_index] == r_tag)
                r_way_hit[w] = 1'b1;
    end
    assign r_cache_hit = |r_way_hit;
    always_comb begin
        r_hit_way = '0;
        for (int w = 0; w < WAYS; w++)
            if (r_way_hit[w]) r_hit_way = WAY_BITS'(w);
    end

    logic [WAYS-1:0]     w_way_hit;
    logic                w_cache_hit;
    logic [WAY_BITS-1:0] w_hit_way;

    always_comb begin
        w_way_hit = '0;
        for (int w = 0; w < WAYS; w++)
            if (valid_array[w][w_index] && tag_array[w][w_index] == w_tag)
                w_way_hit[w] = 1'b1;
    end
    assign w_cache_hit = |w_way_hit;
    always_comb begin
        w_hit_way = '0;
        for (int w = 0; w < WAYS; w++)
            if (w_way_hit[w]) w_hit_way = WAY_BITS'(w);
    end

    // ========================================================================
    // Dirty eviction check
    // ========================================================================
    logic r_evict_dirty;
    logic w_evict_dirty;

    assign r_evict_dirty = valid_array[replace_way[r_index]][r_index] &&
                           dirty_array[replace_way[r_index]][r_index];
    assign w_evict_dirty = valid_array[replace_way[w_index]][w_index] &&
                           dirty_array[replace_way[w_index]][w_index];

    // ========================================================================
    // WB conflict check for read misses
    // ========================================================================
    logic wb_read_conflict;
    logic [WB_IDX_BITS:0] wb_count;
    always_comb begin
        wb_read_conflict = 1'b0;
        // Check only valid entries between wb_rptr and wb_wptr.
        wb_count = wb_wptr - wb_rptr;
        for (int k = 0; k < WB_DEPTH; k++) begin
            if (k < int'(wb_count)) begin
                int idx;
                idx = (int'(wb_rptr[WB_IDX_BITS-1:0]) + k) & (WB_DEPTH - 1);
                if (wb_addr[idx][31:OFFSET_BITS] == miss_addr_reg[31:OFFSET_BITS]) begin
                    wb_read_conflict = 1'b1;
                end
            end
        end
    end

    // ========================================================================
    // CPU FSM — State register
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) cpu_state_curr <= IDLE;
        else        cpu_state_curr <= cpu_state_next;
    end

    // ========================================================================
    // CPU FSM — Next-state logic
    // ========================================================================
    always_comb begin
        cpu_state_next = cpu_state_curr;
        case (cpu_state_curr)
            IDLE: begin
                if (cpu_req && !cpu_we)     cpu_state_next = READ_LOOKUP;
                else if (cpu_req && cpu_we) cpu_state_next = WRITE_LOOKUP;
            end

            READ_LOOKUP: begin
                if (r_cache_hit)
                    cpu_state_next = IDLE;
                else if (!wb_read_conflict && (!r_evict_dirty || !wb_full))
                    cpu_state_next = REFILL_REQ;
            end

            READ_DONE: begin
                cpu_state_next = is_write_miss_reg ? WRITE_LOOKUP : READ_LOOKUP;
            end

            WRITE_LOOKUP: begin
                if (w_cache_hit)
                    cpu_state_next = IDLE;
                else if (!wb_read_conflict && (!w_evict_dirty || !wb_full))
                    cpu_state_next = REFILL_REQ;
            end

            REFILL_REQ: begin
                if (mem_arready) cpu_state_next = REFILL_DATA;
            end

            REFILL_DATA: begin
                if (mem_rvalid) begin
                    if (refill_cnt == REFILL_LAST)
                        cpu_state_next = READ_DONE;
                    else
                        cpu_state_next = REFILL_REQ;
                end
            end

            default: cpu_state_next = IDLE;
        endcase
    end

    // ========================================================================
    // CPU FSM — Data latches, WB push, refill counter
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            miss_addr_reg     <= '0;
            write_addr_reg    <= '0;
            write_data_reg    <= '0;
            write_strb_reg    <= '0;
            refill_cnt        <= '0;
            wb_wptr           <= '0;
            evict_index_reg   <= '0;
            evict_way_reg     <= '0;
            is_write_miss_reg <= 1'b0;
        end else begin
            case (cpu_state_curr)
                IDLE: begin
                    if (cpu_req) begin
                        miss_addr_reg <= cpu_addr;
                        refill_cnt    <= '0;
                        if (cpu_we) begin
                            write_addr_reg <= cpu_addr;
                            write_data_reg <= cpu_wdata;
                            write_strb_reg <= cpu_wstrb;
                        end
                    end
                end

                READ_LOOKUP: begin
                    if (!r_cache_hit && !wb_read_conflict && (!r_evict_dirty || !wb_full)) begin
                        evict_index_reg   <= r_index;
                        evict_way_reg     <= replace_way[r_index];
                        refill_cnt        <= '0;
                        is_write_miss_reg <= 1'b0;
                        if (r_evict_dirty) begin
                            wb_addr   [wb_wptr[WB_IDX_BITS-1:0]] <=
                                {tag_array[replace_way[r_index]][r_index],
                                 r_index, {OFFSET_BITS{1'b0}}};
                            wb_data   [wb_wptr[WB_IDX_BITS-1:0]] <=
                                {bram_rdata_odd[replace_way[r_index]],
                                 bram_rdata_even[replace_way[r_index]]};
                            wb_is_line[wb_wptr[WB_IDX_BITS-1:0]] <= 1'b1;
                            wb_wptr <= wb_wptr + 1'b1;
                        end
                    end
                end

                WRITE_LOOKUP: begin
                    if (!w_cache_hit && !wb_read_conflict && (!w_evict_dirty || !wb_full)) begin
                        evict_index_reg   <= w_index;
                        evict_way_reg     <= replace_way[w_index];
                        refill_cnt        <= '0;
                        is_write_miss_reg <= 1'b1;
                        if (w_evict_dirty) begin
                            wb_addr   [wb_wptr[WB_IDX_BITS-1:0]] <=
                                {tag_array[replace_way[w_index]][w_index],
                                 w_index, {OFFSET_BITS{1'b0}}};
                            wb_data   [wb_wptr[WB_IDX_BITS-1:0]] <=
                                {bram_rdata_odd[replace_way[w_index]],
                                 bram_rdata_even[replace_way[w_index]]};
                            wb_is_line[wb_wptr[WB_IDX_BITS-1:0]] <= 1'b1;
                            wb_wptr <= wb_wptr + 1'b1;
                        end
                    end
                end

                REFILL_DATA: begin
                    if (mem_rvalid) begin
                        if (refill_cnt == REFILL_LAST) refill_cnt <= '0;
                        else                           refill_cnt <= refill_cnt + 1'b1;
                    end
                end

                default: ;
            endcase
        end
    end

    // ========================================================================
    // Write-hit merged data (combinational from registered BRAM output)
    // ========================================================================
    logic [63:0] wr_merged;
    always_comb begin
        wr_merged = w_word[0] ? bram_rdata_odd[w_hit_way] : bram_rdata_even[w_hit_way];
        if (!write_addr_reg[2]) begin
            for (int b = 0; b < 4; b++)
                if (write_strb_reg[b]) wr_merged[b*8 +: 8] = write_data_reg[b*8 +: 8];
        end else begin
            for (int b = 0; b < 4; b++)
                if (write_strb_reg[b]) wr_merged[32 + b*8 +: 8] = write_data_reg[b*8 +: 8];
        end
    end

    // ========================================================================
    // BRAM write mux
    // ========================================================================
    always_comb begin
        for (int w = 0; w < WAYS; w++) begin
            bram_we_even[w]    = 1'b0;
            bram_we_odd[w]     = 1'b0;
            bram_waddr[w]      = '0;
            bram_wdata_even[w] = '0;
            bram_wdata_odd[w]  = '0;
        end
        if (cpu_state_curr == REFILL_DATA && mem_rvalid) begin
            bram_we_even   [evict_way_reg] = 1'b1;
            bram_we_odd    [evict_way_reg] = 1'b1;
            bram_waddr     [evict_way_reg] = refill_waddr;
            bram_wdata_even[evict_way_reg] = mem_rdata[63:0];
            bram_wdata_odd [evict_way_reg] = mem_rdata[127:64];
        end else if (cpu_state_curr == WRITE_LOOKUP && w_cache_hit) begin
            bram_waddr[w_hit_way] = w_bram_waddr_base;
            if (w_word[0]) begin
                bram_we_odd [w_hit_way] = 1'b1;
                bram_wdata_odd [w_hit_way] = wr_merged;
            end else begin
                bram_we_even[w_hit_way] = 1'b1;
                bram_wdata_even[w_hit_way] = wr_merged;
            end
        end
    end

    // ========================================================================
    // BRAM read address (presented 1 cycle early)
    // ========================================================================
    logic [INDEX_BITS+WORD_OFFSET_BITS-1:0] linear_raddr;
    always_comb begin
        if (cpu_state_curr == IDLE)
            linear_raddr = {cpu_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS],
                            cpu_addr[OFFSET_BITS-1:3]};
        else if (cpu_state_curr == READ_LOOKUP || cpu_state_curr == READ_DONE ||
                 cpu_state_curr == REFILL_DATA || cpu_state_curr == REFILL_REQ)
            linear_raddr = {r_index, r_word};
        else
            linear_raddr = {w_index, w_word};
    end
    assign bram_raddr = linear_raddr[INDEX_BITS+WORD_OFFSET_BITS-1:1];

    // ========================================================================
    // BRAM instances (two per way: even and odd words)
    // ========================================================================
    generate
        for (genvar w = 0; w < WAYS; w++) begin : gen_bram
            bram_sdp #(.WIDTH(64), .DEPTH(BRAM_DEPTH)) u_bram_even (
                .clk   (clk),
                .we    (bram_we_even[w]),
                .waddr (bram_waddr[w]),
                .wdata (bram_wdata_even[w]),
                .raddr (bram_raddr),
                .rdata (bram_rdata_even[w])
            );
            bram_sdp #(.WIDTH(64), .DEPTH(BRAM_DEPTH)) u_bram_odd (
                .clk   (clk),
                .we    (bram_we_odd[w]),
                .waddr (bram_waddr[w]),
                .wdata (bram_wdata_odd[w]),
                .raddr (bram_raddr),
                .rdata (bram_rdata_odd[w])
            );
        end
    endgenerate

    // ========================================================================
    // WB FSM — State register
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) wb_state_curr <= WB_IDLE;
        else        wb_state_curr <= wb_state_next;
    end

    // ========================================================================
    // WB FSM — Next-state logic
    // ========================================================================
    always_comb begin
        wb_state_next = wb_state_curr;
        case (wb_state_curr)
            WB_IDLE: begin
                if (!wb_empty) wb_state_next = WB_DRAIN_ADDR;
            end
            WB_DRAIN_ADDR: begin
                if (mem_awready) wb_state_next = WB_DRAIN_DATA;
            end
            WB_DRAIN_DATA: begin
                if (mem_wready) wb_state_next = WB_DRAIN_RESP;
            end
            WB_DRAIN_RESP: begin
                if (mem_bvalid) begin
                    if (!wb_is_line[wb_rptr_idx] || wb_drain_cnt == REFILL_LAST)
                        wb_state_next = WB_IDLE;
                    else
                        wb_state_next = WB_DRAIN_ADDR;
                end
            end
            default: wb_state_next = WB_IDLE;
        endcase
    end

    // ========================================================================
    // WB FSM — Drain counter and FIFO pop
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wb_rptr      <= '0;
            wb_drain_cnt <= '0;
        end else if (wb_state_curr == WB_DRAIN_RESP && mem_bvalid) begin
            if (!wb_is_line[wb_rptr_idx] || wb_drain_cnt == REFILL_LAST) begin
                wb_rptr      <= wb_rptr + 1'b1;
                wb_drain_cnt <= '0;
            end else begin
                wb_drain_cnt <= wb_drain_cnt + 1'b1;
            end
        end
    end

    // ========================================================================
    // Tag / valid / dirty / replace_way update
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int s = 0; s < NUM_SETS; s++) begin
                replace_way[s] <= '0;
                for (int w = 0; w < WAYS; w++) begin
                    valid_array[w][s] <= 1'b0;
                    dirty_array[w][s] <= 1'b0;
                end
            end
        end else begin
            if (cpu_state_curr == REFILL_DATA && mem_rvalid && refill_cnt == REFILL_LAST) begin
                tag_array  [evict_way_reg][evict_index_reg] <=
                    is_write_miss_reg ? w_tag : r_tag;
                valid_array[evict_way_reg][evict_index_reg] <= 1'b1;
                dirty_array[evict_way_reg][evict_index_reg] <= 1'b0;
                if (WAYS > 1)
                    replace_way[evict_index_reg] <= replace_way[evict_index_reg] + 1'b1;
            end
            if (cpu_state_curr == WRITE_LOOKUP && w_cache_hit)
                dirty_array[w_hit_way][w_index] <= 1'b1;
        end
    end

    // ========================================================================
    // Output logic
    // ========================================================================
    assign cpu_ack = (cpu_state_curr == READ_LOOKUP  && r_cache_hit) ||
                     (cpu_state_curr == WRITE_LOOKUP && w_cache_hit);

    // cpu_rdata: use registered BRAM output (valid in READ_LOOKUP after IDLE presented address)
    logic [63:0] cpu_rdata_word;
    assign cpu_rdata_word = r_word[0] ? bram_rdata_odd[r_hit_way] : bram_rdata_even[r_hit_way];
    assign cpu_rdata = miss_addr_reg[2] ? cpu_rdata_word[63:32] : cpu_rdata_word[31:0];

    // Read channel (refill)
    logic [31:0] refill_base_addr;
    assign refill_base_addr = is_write_miss_reg ? write_addr_reg : miss_addr_reg;

    assign mem_arvalid = (cpu_state_curr == REFILL_REQ);
    assign mem_araddr  = {refill_base_addr[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}} |
                         (32'(refill_cnt) << 4);
    assign mem_arprot  = 3'b000;
    assign mem_rready  = (cpu_state_curr == REFILL_DATA);

    // Write channel (WB drain)
    logic [1:0] wb_word_pos;
    assign wb_word_pos = wb_addr[wb_rptr_idx][3:2];

    assign mem_awvalid = (wb_state_curr == WB_DRAIN_ADDR);
    assign mem_awprot  = 3'b000;
    assign mem_awaddr  = wb_is_line[wb_rptr_idx]
                         ? ({wb_addr[wb_rptr_idx][31:OFFSET_BITS], {OFFSET_BITS{1'b0}}} |
                            (32'(wb_drain_cnt) << 4))
                         : {wb_addr[wb_rptr_idx][31:4], 4'b0000};

    assign mem_wvalid  = (wb_state_curr == WB_DRAIN_DATA);
    assign mem_wdata   = wb_is_line[wb_rptr_idx]
                         ? (wb_data[wb_rptr_idx] >> (32'(wb_drain_cnt) << 7))
                         : (128'(wb_data[wb_rptr_idx][31:0]) << (wb_word_pos * 32));
    assign mem_wstrb   = wb_is_line[wb_rptr_idx]
                         ? 16'hFFFF
                         : (16'(wb_wstrb_w[wb_rptr_idx]) << (wb_word_pos * 4));

    assign mem_bready  = (wb_state_curr == WB_DRAIN_RESP);

endmodule
