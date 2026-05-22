// ============================================================================
// ICache with Next-Line Prefetch
// ============================================================================
// Description: Read-only instruction cache with single-entry prefetch buffer.
//   - On demand miss: refill cacheline, then prefetch next line into buffer
//   - On buffer hit: move data to cache, issue cpu_ack
//   - On flush (branch/jump): abort pending prefetch, discard in-flight AXI
//
// Parameters:
//   CACHE_SIZE : Total cache size in bytes
//   WAYS       : Set-associativity
//   LINE_SIZE  : Cacheline size in bytes (must be multiple of 16)
// ============================================================================

module icache #(
    parameter int CACHE_SIZE = 4096,
    parameter int WAYS       = 1,
    parameter int LINE_SIZE  = 16
) (
    input  logic        clk,
    input  logic        rst_n,

    // CPU-side simple req/ack interface
    input  logic        cpu_req,
    input  logic [31:0] cpu_addr,
    output logic [31:0] cpu_rdata,
    output logic        cpu_ack,

    // Flush from pipeline (branch/jump): abort prefetch
    input  logic        flush,

    // Memory-side AXI4-Lite read-only interface (128-bit data bus)
    output logic [31:0]  mem_araddr,
    output logic [2:0]   mem_arprot,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic [1:0]   mem_rresp,
    input  logic         mem_rvalid,
    output logic         mem_rready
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

    localparam int XFERS_PER_LINE   = WORDS_PER_LINE / 2;
    localparam int XFER_BITS        = (XFERS_PER_LINE > 1) ? $clog2(XFERS_PER_LINE) : 1;
    localparam logic [XFER_BITS:0] REFILL_LAST = XFERS_PER_LINE - 1;

    // ========================================================================
    // State machine
    // ========================================================================
    typedef enum logic [2:0] {
        IDLE,
        READ_LOOKUP,
        REFILL_REQ,
        REFILL_DATA,
        REFILL_DONE,
        PREFETCH_REQ,
        PREFETCH_DATA,
        PREFETCH_DISCARD
    } state_e;

    state_e state_curr, state_next;

    // ========================================================================
    // Cache storage arrays
    // ========================================================================
    (* ram_style = "distributed" *) logic [TAG_BITS-1:0] tag_array [WAYS][NUM_SETS];
    logic                valid_array [WAYS][NUM_SETS];
    logic [WAY_BITS-1:0] replace_way [NUM_SETS];

    // BRAM: two 64-bit BRAMs per way (even/odd words), depth = NUM_SETS * XFERS_PER_LINE
    localparam int BRAM_AW    = INDEX_BITS + WORD_OFFSET_BITS - 1;
    localparam int BRAM_DEPTH = NUM_SETS * XFERS_PER_LINE;

    logic              bram_we    [WAYS];
    logic [BRAM_AW-1:0] bram_waddr [WAYS];
    logic [63:0]       bram_wdata_even [WAYS];
    logic [63:0]       bram_wdata_odd  [WAYS];
    logic [BRAM_AW-1:0] bram_raddr;
    logic [63:0]       bram_rdata_even [WAYS];
    logic [63:0]       bram_rdata_odd  [WAYS];
    logic [63:0]       data_ram_rd [WAYS];

    // Refill write address: {req_index, refill_cnt_lower}
    logic [BRAM_AW-1:0] refill_waddr;
    generate
        if (XFERS_PER_LINE == 1)
            assign refill_waddr = req_index;
        else
            assign refill_waddr = {req_index, refill_cnt[WORD_OFFSET_BITS-2:0]};
    endgenerate

    // ========================================================================
    // Prefetch buffer (single entry)
    // ========================================================================
    logic                pb_valid;
    logic [TAG_BITS-1:0] pb_tag;
    logic [INDEX_BITS-1:0] pb_index;
    logic [63:0]         pb_data [WORDS_PER_LINE];

    // ========================================================================
    // Internal registers
    // ========================================================================
    logic [31:0]        miss_addr_reg;
    logic [31:0]        prefetch_addr_reg;
    logic [XFER_BITS:0] refill_cnt;

    // ========================================================================
    // Address decomposition (demand)
    // ========================================================================
    logic [TAG_BITS-1:0]         req_tag;
    logic [INDEX_BITS-1:0]       req_index;
    logic [WORD_OFFSET_BITS-1:0] req_word;

    assign req_tag   = miss_addr_reg[31 : INDEX_BITS + OFFSET_BITS];
    assign req_index = miss_addr_reg[INDEX_BITS + OFFSET_BITS - 1 : OFFSET_BITS];
    assign req_word  = miss_addr_reg[OFFSET_BITS - 1 : 3];

    // ========================================================================
    // Address decomposition (prefetch)
    // ========================================================================
    logic [TAG_BITS-1:0]   pf_tag;
    logic [INDEX_BITS-1:0] pf_index;

    assign pf_tag   = prefetch_addr_reg[31 : INDEX_BITS + OFFSET_BITS];
    assign pf_index = prefetch_addr_reg[INDEX_BITS + OFFSET_BITS - 1 : OFFSET_BITS];

    // ========================================================================
    // Hit detection (cache)
    // ========================================================================
    logic [WAYS-1:0]     way_hit;
    logic                cache_hit;
    logic [WAY_BITS-1:0] hit_way;

    always_comb begin
        way_hit = '0;
        for (int w = 0; w < WAYS; w++)
            if (valid_array[w][req_index] && tag_array[w][req_index] == req_tag)
                way_hit[w] = 1'b1;
    end
    assign cache_hit = |way_hit;
    always_comb begin
        hit_way = '0;
        for (int w = 0; w < WAYS; w++)
            if (way_hit[w]) hit_way = WAY_BITS'(w);
    end

    // ========================================================================
    // Prefetch buffer hit detection
    // ========================================================================
    logic pb_hit;
    assign pb_hit = pb_valid && (pb_tag == req_tag) && (pb_index == req_index);

    // ========================================================================
    // Prefetch validity checks
    // ========================================================================
    // Next cacheline address (combinational from miss_addr_reg)
    logic [31:0] pf_addr_next;
    assign pf_addr_next = {miss_addr_reg[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}}
                          + LINE_SIZE[31:0];

    // Cross 4KB page boundary check
    logic pf_cross_page;
    assign pf_cross_page = (pf_addr_next[11:OFFSET_BITS] == '0);

    // Already in cache check
    logic pf_in_cache;
    always_comb begin
        pf_in_cache = 1'b0;
        for (int w = 0; w < WAYS; w++)
            if (valid_array[w][pf_index] && tag_array[w][pf_index] == pf_tag)
                pf_in_cache = 1'b1;
    end

    // Already in prefetch buffer check
    logic pf_in_buffer;
    assign pf_in_buffer = pb_valid && (pb_tag == pf_tag) && (pb_index == pf_index);

    // Should we prefetch?
    logic do_prefetch;
    assign do_prefetch = !pf_cross_page && !pf_in_cache && !pf_in_buffer;

    // ========================================================================
    // State register
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state_curr <= IDLE;
        else        state_curr <= state_next;
    end

    // ========================================================================
    // Next-state logic
    // ========================================================================
    always_comb begin
        state_next = state_curr;
        case (state_curr)
            IDLE: begin
                if (cpu_req) state_next = READ_LOOKUP;
            end

            READ_LOOKUP: begin
                if (cache_hit || pb_hit) begin
                    if (came_from_refill && do_prefetch)
                        state_next = PREFETCH_REQ;
                    else
                        state_next = IDLE;
                end else begin
                    state_next = REFILL_REQ;
                end
            end

            REFILL_REQ: begin
                if (mem_arready) state_next = REFILL_DATA;
            end

            REFILL_DATA: begin
                if (mem_rvalid) begin
                    if (refill_cnt == REFILL_LAST) begin
                        state_next = REFILL_DONE;
                    end else begin
                        state_next = REFILL_REQ;
                    end
                end
            end

            REFILL_DONE: begin
                state_next = READ_LOOKUP;
            end

            PREFETCH_REQ: begin
                if (flush)
                    state_next = IDLE;          // abort before AXI handshake
                else if (mem_arready)
                    state_next = PREFETCH_DATA;
            end

            PREFETCH_DATA: begin
                if (flush) begin
                    state_next = PREFETCH_DISCARD;
                end else if (mem_rvalid && refill_cnt == REFILL_LAST) begin
                    state_next = IDLE;
                end else if (mem_rvalid) begin
                    state_next = PREFETCH_REQ;
                end
            end

            PREFETCH_DISCARD: begin
                // Drain remaining AXI beats, discard data
                if (mem_rvalid && refill_cnt == REFILL_LAST)
                    state_next = IDLE;
                else if (mem_rvalid)
                    state_next = PREFETCH_REQ;  // multi-beat: re-request next chunk
            end

            default: state_next = IDLE;
        endcase
    end

    // ========================================================================
    // Track whether we just came from a refill (to trigger prefetch)
    // ========================================================================
    logic came_from_refill;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            came_from_refill <= 1'b0;
        else begin
            if (state_curr == REFILL_DONE)
                came_from_refill <= 1'b1;
            else if (state_curr == READ_LOOKUP)
                came_from_refill <= 1'b0;
        end
    end

    // ========================================================================
    // Miss address, prefetch address, refill counter
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            miss_addr_reg     <= '0;
            prefetch_addr_reg <= '0;
            refill_cnt        <= '0;
        end else begin
            case (state_curr)
                IDLE: begin
                    if (cpu_req) begin
                        miss_addr_reg <= cpu_addr;
                        refill_cnt    <= '0;
                    end
                end

                READ_LOOKUP: begin
                    if ((cache_hit || pb_hit) && came_from_refill) begin
                        // Latch prefetch address for next prefetch
                        prefetch_addr_reg <= pf_addr_next;
                        refill_cnt        <= '0;
                    end
                    if (cpu_req && (cache_hit || pb_hit))
                        miss_addr_reg <= cpu_addr;
                end

                REFILL_DATA: begin
                    if (mem_rvalid) begin
                        if (refill_cnt == REFILL_LAST)
                            refill_cnt <= '0;
                        else
                            refill_cnt <= refill_cnt + 1'b1;
                    end
                end

                PREFETCH_DATA, PREFETCH_DISCARD: begin
                    if (mem_rvalid) begin
                        if (refill_cnt == REFILL_LAST)
                            refill_cnt <= '0;
                        else
                            refill_cnt <= refill_cnt + 1'b1;
                    end
                end

                default: ;
            endcase
        end
    end

    // ========================================================================
    // BRAM write mux (refill and pb_hit are mutually exclusive states)
    // ========================================================================
    always_comb begin
        for (int w = 0; w < WAYS; w++) begin
            bram_we[w]         = 1'b0;
            bram_waddr[w]      = '0;
            bram_wdata_even[w] = '0;
            bram_wdata_odd[w]  = '0;
        end
        if (state_curr == REFILL_DATA && mem_rvalid) begin
            bram_we        [replace_way[req_index]] = 1'b1;
            bram_waddr     [replace_way[req_index]] = refill_waddr;
            bram_wdata_even[replace_way[req_index]] = mem_rdata[63:0];
            bram_wdata_odd [replace_way[req_index]] = mem_rdata[127:64];
        end else if (state_curr == READ_LOOKUP && pb_hit) begin
            bram_we        [replace_way[pb_index]] = 1'b1;
            bram_waddr     [replace_way[pb_index]] = BRAM_AW'(pb_index);
            bram_wdata_even[replace_way[pb_index]] = pb_data[0];
            bram_wdata_odd [replace_way[pb_index]] = pb_data[1];
        end
    end

    // ========================================================================
    // Prefetch buffer
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pb_valid <= 1'b0;
            pb_tag   <= '0;
            pb_index <= '0;
            for (int i = 0; i < WORDS_PER_LINE; i++) pb_data[i] <= '0;
        end else begin
            // Write prefetch data into buffer
            if (state_curr == PREFETCH_DATA && mem_rvalid && !flush) begin
                pb_tag   <= pf_tag;
                pb_index <= pf_index;
                if (XFERS_PER_LINE == 1) begin
                    pb_data[0] <= mem_rdata[63:0];
                    pb_data[1] <= mem_rdata[127:64];
                end else begin
                    pb_data[{refill_cnt[XFER_BITS-1:0], 1'b0}] <= mem_rdata[63:0];
                    pb_data[{refill_cnt[XFER_BITS-1:0], 1'b1}] <= mem_rdata[127:64];
                end
                if (refill_cnt == REFILL_LAST)
                    pb_valid <= 1'b1;
            end
            // Buffer hit consumed
            if (state_curr == READ_LOOKUP && pb_hit)
                pb_valid <= 1'b0;
            // Flush: invalidate buffer
            if (flush) pb_valid <= 1'b0;
        end
    end

    // ========================================================================
    // Tag / valid / replace_way update
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int s = 0; s < NUM_SETS; s++) begin
                replace_way[s] <= '0;
                for (int w = 0; w < WAYS; w++)
                    valid_array[w][s] <= 1'b0;
            end
        end else begin
            // Demand refill complete
            if (state_curr == REFILL_DATA && mem_rvalid && refill_cnt == REFILL_LAST) begin
                tag_array  [replace_way[req_index]][req_index] <= req_tag;
                valid_array[replace_way[req_index]][req_index] <= 1'b1;
                if (WAYS > 1)
                    replace_way[req_index] <= replace_way[req_index] + 1'b1;
            end
            // Buffer hit: move to cache
            if (state_curr == READ_LOOKUP && pb_hit) begin
                tag_array  [replace_way[pb_index]][pb_index] <= pb_tag;
                valid_array[replace_way[pb_index]][pb_index] <= 1'b1;
                if (WAYS > 1)
                    replace_way[pb_index] <= replace_way[pb_index] + 1'b1;
            end
        end
    end

    // ========================================================================
    // BRAM read address (presented 1 cycle early: in IDLE for normal hit,
    // in REFILL_DONE for post-refill hit)
    // ========================================================================
    logic [INDEX_BITS+WORD_OFFSET_BITS-1:0] linear_raddr;
    always_comb begin
        if (state_curr == IDLE)
            linear_raddr = {cpu_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS],
                            cpu_addr[OFFSET_BITS-1:3]};
        else
            linear_raddr = {req_index, req_word};
    end
    assign bram_raddr = linear_raddr[INDEX_BITS+WORD_OFFSET_BITS-1:1];

    // Select 64-bit word from even/odd BRAM outputs
    always_comb begin
        for (int w = 0; w < WAYS; w++)
            data_ram_rd[w] = req_word[0] ? bram_rdata_odd[w] : bram_rdata_even[w];
    end

    // ========================================================================
    // BRAM instances (two per way: even and odd words)
    // ========================================================================
    generate
        for (genvar w = 0; w < WAYS; w++) begin : gen_bram
            bram_sdp #(.WIDTH(64), .DEPTH(BRAM_DEPTH)) u_bram_even (
                .clk   (clk),
                .we    (bram_we[w]),
                .waddr (bram_waddr[w]),
                .wdata (bram_wdata_even[w]),
                .raddr (bram_raddr),
                .rdata (bram_rdata_even[w])
            );
            bram_sdp #(.WIDTH(64), .DEPTH(BRAM_DEPTH)) u_bram_odd (
                .clk   (clk),
                .we    (bram_we[w]),
                .waddr (bram_waddr[w]),
                .wdata (bram_wdata_odd[w]),
                .raddr (bram_raddr),
                .rdata (bram_rdata_odd[w])
            );
        end
    endgenerate

    // ========================================================================
    // Output logic
    // ========================================================================
    assign cpu_ack = (state_curr == READ_LOOKUP) && (cache_hit || pb_hit);

    always_comb begin
        if (state_curr == READ_LOOKUP && pb_hit) begin
            // Serve from prefetch buffer: req_word selects 64-bit word, addr[2] selects half
            cpu_rdata = miss_addr_reg[2] ? pb_data[req_word][63:32]
                                         : pb_data[req_word][31:0];
        end else begin
            // Serve from cache
            cpu_rdata = miss_addr_reg[2] ? data_ram_rd[hit_way][63:32]
                                         : data_ram_rd[hit_way][31:0];
        end
    end

    // AXI outputs
    assign mem_arvalid = (state_curr == REFILL_REQ) || (state_curr == PREFETCH_REQ);
    assign mem_rready  = (state_curr == REFILL_DATA)
                       || (state_curr == PREFETCH_DATA)
                       || (state_curr == PREFETCH_DISCARD);
    assign mem_arprot  = 3'b000;

    generate
        if (XFERS_PER_LINE == 1) begin : gen_araddr_single
            assign mem_araddr = (state_curr == PREFETCH_REQ)
                                ? {prefetch_addr_reg[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}}
                                : {miss_addr_reg[31:OFFSET_BITS],     {OFFSET_BITS{1'b0}}};
        end else begin : gen_araddr_multi
            assign mem_araddr = (state_curr == PREFETCH_REQ)
                                ? {prefetch_addr_reg[31:OFFSET_BITS],
                                   refill_cnt[XFER_BITS-1:0], 4'b0000}
                                : {miss_addr_reg[31:OFFSET_BITS],
                                   refill_cnt[XFER_BITS-1:0], 4'b0000};
        end
    endgenerate

endmodule
