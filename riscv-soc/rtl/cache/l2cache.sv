// ============================================================================
// Unified L2 Cache for RV64 cached-perf path
// ----------------------------------------------------------------------------
// Features
//   - unified I/D L2
//   - 128-bit cacheline
//   - write-back, write-allocate
//   - D-port MMIO bypass (0x60xx_xxxx)
//   - I-port exact-window read support (can merge two aligned lines)
// ----------------------------------------------------------------------------
// Notes
//   - I side requests a 128-bit exact fetch window starting at ic_araddr.
//   - D side requests 128-bit aligned line reads/writes from the L1 DCache.
//   - Only one foreground transaction is serviced at a time.
// ============================================================================

module l2cache #(
    parameter int CACHE_SIZE = 32768,
    parameter int WAYS       = 4,
    parameter int LINE_SIZE  = 16
) (
    input  logic         clk,
    input  logic         rst_n,

    // L1 ICache interface
    input  logic [63:0]  ic_araddr,
    input  logic         ic_arvalid,
    output logic         ic_arready,
    output logic [127:0] ic_rdata,
    output logic         ic_rvalid,
    input  logic         ic_rready,

    // L1 DCache interface
    input  logic [63:0]  dc_araddr,
    input  logic         dc_arvalid,
    output logic         dc_arready,
    output logic [127:0] dc_rdata,
    output logic         dc_rvalid,
    input  logic         dc_rready,
    input  logic [63:0]  dc_awaddr,
    input  logic         dc_awvalid,
    input  logic         dc_aw_is_sc,
    output logic         dc_awready,
    input  logic [127:0] dc_wdata,
    input  logic [15:0]  dc_wstrb,
    input  logic         dc_wvalid,
    output logic         dc_wready,
    output logic         dc_bvalid,
    input  logic         dc_bready,

    // Memory interface
    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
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

    localparam int ENTRIES    = (CACHE_SIZE < LINE_SIZE) ? 1 : (CACHE_SIZE / LINE_SIZE);
    localparam int NUM_SETS   = (ENTRIES < WAYS) ? 1 : (ENTRIES / WAYS);
    localparam int INDEX_BITS = (NUM_SETS > 1) ? $clog2(NUM_SETS) : 1;
    localparam int WAY_BITS   = (WAYS > 1) ? $clog2(WAYS) : 1;
    localparam int TAG_BITS   = 60 - INDEX_BITS; // line key = addr[63:4]

    typedef enum logic [4:0] {
        ST_IDLE,
        ST_LOOKUP,
        ST_RESP_I,
        ST_RESP_DR,
        ST_RESP_DW,
        ST_INSTALL_WRITE,
        ST_BYPASS_R_REQ,
        ST_BYPASS_R_WAIT,
        ST_BYPASS_W_AW,
        ST_BYPASS_W_W,
        ST_BYPASS_W_B,
        ST_WB_AW,
        ST_WB_W,
        ST_WB_B,
        ST_REFILL_REQ,
        ST_REFILL_WAIT
    } state_e;

    typedef enum logic [1:0] {
        REQ_IC_READ,
        REQ_DC_READ,
        REQ_DC_WRITE
    } req_e;

    state_e state;
    req_e   req_kind;

    logic [TAG_BITS-1:0] tag_array   [0:WAYS-1][0:NUM_SETS-1];
    logic                valid_array [0:WAYS-1][0:NUM_SETS-1];
    logic                dirty_array [0:WAYS-1][0:NUM_SETS-1];
    logic [127:0]        data_array  [0:WAYS-1][0:NUM_SETS-1];
    logic [WAY_BITS-1:0] replace_way [0:NUM_SETS-1];

    logic [63:0]  req_addr_reg;
    logic [127:0] req_wdata_reg;
    logic [15:0]  req_wstrb_reg;
    logic         req_is_sc_reg;

    logic         dc_wr_addr_valid;
    logic         dc_wr_is_sc_valid;
    logic [63:0]  dc_wr_addr_reg;
    logic         dc_wr_is_sc_reg;

    logic [63:0]  line0_addr;
    logic [63:0]  line1_addr;
    logic         need_line1;
    logic         req_is_mmio;
    logic         req_is_uncached;
    logic         req_is_bypass;
    logic [3:0]   req_offset;

    logic [INDEX_BITS-1:0] line0_index;
    logic [INDEX_BITS-1:0] line1_index;
    logic [TAG_BITS-1:0]   line0_tag;
    logic [TAG_BITS-1:0]   line1_tag;

    logic [WAYS-1:0] line0_hit_way_oh;
    logic [WAYS-1:0] line1_hit_way_oh;
    logic            line0_hit;
    logic            line1_hit;
    logic [WAY_BITS-1:0] line0_hit_way;
    logic [WAY_BITS-1:0] line1_hit_way;

    logic [127:0] line0_data;
    logic [127:0] line1_data;
    logic [255:0] ic_concat;
    logic [255:0] ic_shifted;
    logic [127:0] ic_window_data;

    logic         miss_on_line1;
    logic [63:0]  fill_addr_reg;
    logic [INDEX_BITS-1:0] fill_index;
    logic [TAG_BITS-1:0]   fill_tag;
    logic [WAY_BITS-1:0]   fill_hit_way;
    logic                  fill_hit;
    logic [WAY_BITS-1:0]   fill_victim_way;
    logic                  fill_victim_valid;
    logic                  fill_victim_dirty;
    logic [63:0]           fill_victim_addr;
    logic [127:0]          fill_victim_data;
    logic [63:0]           bypass_w_addr;
    logic [63:0]           inv_line_addr;
    logic [INDEX_BITS-1:0] inv_index;
    logic [TAG_BITS-1:0]   inv_tag;
    logic [WAYS-1:0]       inv_hit_way_oh;
    logic                  inv_accept;
    logic                  inv_matches_line0;
    logic                  inv_matches_line1;
    logic                  inv_matches_fill;
    logic                  inv_replay_reg;
    logic                  line0_hit_eff;
    logic                  line1_hit_eff;
    // Tracks cancelation of an in-flight exclusive atomic commit beat
    // (SC or AMO write phase) due to a peer invalidate.
    logic                  sc_cancel_reg;

    integer way, set;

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

    assign line0_addr  = {req_addr_reg[63:4], 4'b0};
    assign line1_addr  = {req_addr_reg[63:4], 4'b0} + 64'd16;
    assign need_line1    = (req_kind == REQ_IC_READ) && (req_addr_reg[3:0] != 4'h0);
    assign req_is_mmio   = (req_kind != REQ_IC_READ) && (req_addr_reg[31:24] == 8'h60);
    assign req_is_uncached = (req_kind != REQ_IC_READ) &&
                             (req_addr_reg >= 64'h0000_0000_800F_0000) &&
                             (req_addr_reg <  64'h0000_0000_8010_0000);
    assign req_is_bypass = req_is_mmio || req_is_uncached;
    assign req_offset  = req_addr_reg[3:0];
    assign inv_line_addr = {inv_addr[63:4], 4'b0};
    assign inv_index     = inv_line_addr[4 + INDEX_BITS - 1 : 4];
    assign inv_tag       = inv_line_addr[63 : 4 + INDEX_BITS];
    assign inv_accept    = inv_valid && inv_ready;

    assign line0_index = line0_addr[4 + INDEX_BITS - 1 : 4];
    assign line1_index = line1_addr[4 + INDEX_BITS - 1 : 4];
    assign line0_tag   = line0_addr[63 : 4 + INDEX_BITS];
    assign line1_tag   = line1_addr[63 : 4 + INDEX_BITS];

    always_comb begin
        line0_hit_way_oh = '0;
        line1_hit_way_oh = '0;
        for (int w = 0; w < WAYS; w = w + 1) begin
            if (valid_array[w][line0_index] && (tag_array[w][line0_index] == line0_tag))
                line0_hit_way_oh[w] = 1'b1;
            if (valid_array[w][line1_index] && (tag_array[w][line1_index] == line1_tag))
                line1_hit_way_oh[w] = 1'b1;
        end
    end
    always_comb begin
        inv_hit_way_oh = '0;
        for (int w = 0; w < WAYS; w = w + 1) begin
            if (valid_array[w][inv_index] && (tag_array[w][inv_index] == inv_tag))
                inv_hit_way_oh[w] = 1'b1;
        end
    end

    assign line0_hit = |line0_hit_way_oh;
    assign line1_hit = |line1_hit_way_oh;
    assign inv_matches_line0 = inv_accept && (inv_line_addr == line0_addr);
    assign inv_matches_line1 = inv_accept && (inv_line_addr == line1_addr);
    assign inv_matches_fill  = inv_accept && (state == ST_REFILL_WAIT) && (inv_line_addr == fill_addr_reg);
    assign line0_hit_eff     = line0_hit && !inv_matches_line0;
    assign line1_hit_eff     = line1_hit && !inv_matches_line1;

    always_comb begin
        line0_hit_way = '0;
        line1_hit_way = '0;
        for (int w = 0; w < WAYS; w = w + 1) begin
            if (line0_hit_way_oh[w]) line0_hit_way = WAY_BITS'(w);
            if (line1_hit_way_oh[w]) line1_hit_way = WAY_BITS'(w);
        end
    end

    assign line0_data = data_array[line0_hit_way][line0_index];
    assign line1_data = data_array[line1_hit_way][line1_index];
    assign ic_concat  = {line1_data, line0_data};
    assign ic_shifted = ic_concat >> (req_offset * 8);
    assign ic_window_data = ic_shifted[127:0];

    assign miss_on_line1 = (req_kind == REQ_IC_READ) && line0_hit_eff && need_line1 && !line1_hit_eff;

    assign fill_index = fill_addr_reg[4 + INDEX_BITS - 1 : 4];
    assign fill_tag   = fill_addr_reg[63 : 4 + INDEX_BITS];

    logic [WAYS-1:0] fill_hit_way_oh;
    always_comb begin
        fill_hit_way_oh = '0;
        for (int w = 0; w < WAYS; w = w + 1)
            if (valid_array[w][fill_index] && (tag_array[w][fill_index] == fill_tag))
                fill_hit_way_oh[w] = 1'b1;
    end
    assign fill_hit = |fill_hit_way_oh;

    always_comb begin
        fill_hit_way = '0;
        for (int w = 0; w < WAYS; w = w + 1)
            if (fill_hit_way_oh[w])
                fill_hit_way = WAY_BITS'(w);
    end

    always_comb begin
        fill_victim_way = replace_way[fill_index];
        for (int w = 0; w < WAYS; w = w + 1) begin
            if (!valid_array[w][fill_index])
                fill_victim_way = WAY_BITS'(w);
        end
    end

    assign fill_victim_valid = valid_array[fill_victim_way][fill_index];
    assign fill_victim_dirty = fill_victim_valid && dirty_array[fill_victim_way][fill_index];
    assign fill_victim_addr  = {tag_array[fill_victim_way][fill_index], fill_index, 4'b0};
    assign fill_victim_data  = data_array[fill_victim_way][fill_index];

    assign ic_arready = (state == ST_IDLE) && !dc_wr_addr_valid && !dc_arvalid;
    assign dc_arready = (state == ST_IDLE) && !dc_wr_addr_valid;
    assign dc_awready = (state == ST_IDLE) && !dc_wr_addr_valid;
    assign dc_wready  = dc_wr_addr_valid && (state == ST_IDLE);
    // Allow peer invalidations even while a D-write address has been latched
    // but its data beat has not arrived yet. Blocking invalidations on
    // dc_wr_addr_valid can deadlock two writers that both perform an early
    // store (for example, stack setup in SMP firmware) while the shared-L3
    // wrapper waits for the peer invalidate handshake before issuing the
    // write. The pending D-write has not been installed into L2 yet, so it is
    // still safe to accept and apply the invalidate here; the later lookup
    // will simply observe a miss if the invalidated line was relevant.
    //
    // Also allow invalidations while L2 is in the lower-level bypass read/write
    // states. At that point the local foreground request has already been
    // resolved in the private L2 metadata, and the remaining work is only the
    // write-through / uncached transaction toward L3/DRAM. Accepting the peer
    // invalidate here prevents symmetric write deadlock across harts.
    assign inv_ready  = ((state == ST_IDLE) ||
                         (state == ST_LOOKUP) ||
                         (state == ST_BYPASS_R_REQ) ||
                         (state == ST_BYPASS_R_WAIT) ||
                         (state == ST_BYPASS_W_AW) ||
                         (state == ST_BYPASS_W_W) ||
                         (state == ST_BYPASS_W_B) ||
                         (state == ST_REFILL_REQ) ||
                         (state == ST_REFILL_WAIT));

    assign ic_rvalid = (state == ST_RESP_I);
    assign dc_rvalid = (state == ST_RESP_DR) || ((state == ST_BYPASS_R_WAIT) && mem_rvalid);
    assign dc_bvalid = (state == ST_RESP_DW) || ((state == ST_BYPASS_W_B) && mem_bvalid);

    assign ic_rdata = ic_window_data;
    assign dc_rdata = (state == ST_BYPASS_R_WAIT) ? mem_rdata : line0_data;

    assign mem_arvalid = (state == ST_BYPASS_R_REQ) || (state == ST_REFILL_REQ);
    assign mem_araddr  = ((state == ST_BYPASS_R_REQ) || (state == ST_BYPASS_R_WAIT))
                         ? req_addr_reg : fill_addr_reg;
    assign mem_rready  = (state == ST_BYPASS_R_WAIT) || (state == ST_REFILL_WAIT);

    assign mem_awvalid = (state == ST_BYPASS_W_AW) || (state == ST_WB_AW);
    assign bypass_w_addr = req_is_bypass ? req_addr_reg : {req_addr_reg[63:4], 4'b0};
    assign mem_awaddr  = ((state == ST_BYPASS_W_AW) || (state == ST_BYPASS_W_W) || (state == ST_BYPASS_W_B))
                         ? bypass_w_addr : fill_victim_addr;
    assign mem_wvalid  = (state == ST_BYPASS_W_W) || (state == ST_WB_W);
    assign mem_wdata   = (state == ST_BYPASS_W_W) ? req_wdata_reg : fill_victim_data;
    assign mem_wstrb   = (state == ST_BYPASS_W_W) ? req_wstrb_reg : 16'hFFFF;
    assign mem_bready  = (state == ST_BYPASS_W_B) || (state == ST_WB_B);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= ST_IDLE;
            req_kind       <= REQ_IC_READ;
            req_addr_reg   <= '0;
            req_wdata_reg  <= '0;
            req_wstrb_reg  <= '0;
            req_is_sc_reg  <= 1'b0;
            dc_wr_addr_valid <= 1'b0;
            dc_wr_is_sc_valid <= 1'b0;
            dc_wr_addr_reg <= '0;
            dc_wr_is_sc_reg <= 1'b0;
            fill_addr_reg  <= '0;
            inv_replay_reg <= 1'b0;
            sc_cancel_reg  <= 1'b0;
            for (set = 0; set < NUM_SETS; set = set + 1) begin
                replace_way[set] <= '0;
                for (way = 0; way < WAYS; way = way + 1) begin
                    tag_array[way][set]   <= '0;
                    valid_array[way][set] <= 1'b0;
                    dirty_array[way][set] <= 1'b0;
                    data_array[way][set]  <= '0;
                end
            end
        end else begin
            if (inv_accept) begin
                for (way = 0; way < WAYS; way = way + 1) begin
                    if (inv_hit_way_oh[way]) begin
                        valid_array[way][inv_index] <= 1'b0;
                        dirty_array[way][inv_index] <= 1'b0;
                    end
                end
                if ((state == ST_REFILL_WAIT) && (inv_line_addr == fill_addr_reg))
                    inv_replay_reg <= 1'b1;
                if (req_is_sc_reg &&
                    ((state == ST_BYPASS_W_AW) || (state == ST_BYPASS_W_W) || (state == ST_BYPASS_W_B)) &&
                    (inv_line_addr == line0_addr))
                    sc_cancel_reg <= 1'b1;
            end

            // -------------------------------------------------------------
            // Accept D write address/data pair
            // -------------------------------------------------------------
            if ((state == ST_IDLE) && !dc_wr_addr_valid && dc_awvalid) begin
                dc_wr_addr_valid <= 1'b1;
                dc_wr_addr_reg   <= dc_awaddr;
                dc_wr_is_sc_valid<= 1'b1;
                dc_wr_is_sc_reg  <= dc_aw_is_sc;
            end

            case (state)
                ST_IDLE: begin
                    if (dc_wr_addr_valid && dc_wvalid) begin
                        req_kind      <= REQ_DC_WRITE;
                        req_addr_reg  <= dc_wr_addr_reg;
                        req_wdata_reg <= dc_wdata;
                        req_wstrb_reg <= dc_wstrb;
                        req_is_sc_reg <= dc_wr_is_sc_valid && dc_wr_is_sc_reg;
                        inv_replay_reg <= 1'b0;
                        sc_cancel_reg <= 1'b0;
                        dc_wr_addr_valid <= 1'b0;
                        dc_wr_is_sc_valid <= 1'b0;
                        state <= ST_LOOKUP;
                    end else if (dc_arvalid) begin
                        req_kind      <= REQ_DC_READ;
                        req_addr_reg  <= dc_araddr;
                        req_wdata_reg <= '0;
                        req_wstrb_reg <= '0;
                        req_is_sc_reg <= 1'b0;
                        inv_replay_reg <= 1'b0;
                        sc_cancel_reg <= 1'b0;
                        state <= ST_LOOKUP;
                    end else if (ic_arvalid) begin
                        req_kind      <= REQ_IC_READ;
                        req_addr_reg  <= ic_araddr;
                        req_wdata_reg <= '0;
                        req_wstrb_reg <= '0;
                        req_is_sc_reg <= 1'b0;
                        inv_replay_reg <= 1'b0;
                        sc_cancel_reg <= 1'b0;
                        state <= ST_LOOKUP;
                    end
                end

                ST_LOOKUP: begin
                    if (req_is_bypass) begin
                        if (req_kind == REQ_DC_READ)
                            state <= ST_BYPASS_R_REQ;
                        else
                            state <= ST_BYPASS_W_AW;
                    end else if (req_kind == REQ_DC_WRITE) begin
                        if (line0_hit_eff) begin
                            data_array[line0_hit_way][line0_index]  <= merge_line(line0_data, req_wdata_reg, req_wstrb_reg);
                            dirty_array[line0_hit_way][line0_index] <= 1'b0;
                            if (WAYS > 1)
                                replace_way[line0_index] <= line0_hit_way + 1'b1;
                            state <= ST_BYPASS_W_AW;
                        end else begin
                            fill_addr_reg <= line0_addr;
                            if (fill_victim_dirty)
                                state <= ST_WB_AW;
                            else if (req_wstrb_reg == 16'hFFFF)
                                state <= ST_INSTALL_WRITE;
                            else
                                state <= ST_REFILL_REQ;
                        end
                    end else begin
                        if (line0_hit_eff && (!need_line1 || line1_hit_eff)) begin
                            if (WAYS > 1) begin
                                replace_way[line0_index] <= line0_hit_way + 1'b1;
                                if (need_line1)
                                    replace_way[line1_index] <= line1_hit_way + 1'b1;
                            end
                            if (req_kind == REQ_IC_READ)
                                state <= ST_RESP_I;
                            else
                                state <= ST_RESP_DR;
                        end else begin
                            fill_addr_reg <= miss_on_line1 ? line1_addr : line0_addr;
                            if (fill_victim_dirty)
                                state <= ST_WB_AW;
                            else
                                state <= ST_REFILL_REQ;
                        end
                    end
                end

                ST_RESP_I: begin
                    if (ic_rready)
                        state <= ST_IDLE;
                end

                ST_RESP_DR: begin
                    if (dc_rready)
                        state <= ST_IDLE;
                end

                ST_RESP_DW: begin
                    if (dc_bready) begin
                        req_is_sc_reg <= 1'b0;
                        sc_cancel_reg <= 1'b0;
                        state <= ST_IDLE;
                    end
                end

                ST_INSTALL_WRITE: begin
                    data_array[fill_victim_way][fill_index]  <= req_wstrb_reg == 16'hFFFF
                                                               ? req_wdata_reg
                                                               : merge_line(fill_victim_valid ? fill_victim_data : 128'h0,
                                                                            req_wdata_reg,
                                                                            req_wstrb_reg);
                    tag_array[fill_victim_way][fill_index]   <= fill_tag;
                    valid_array[fill_victim_way][fill_index] <= 1'b1;
                    dirty_array[fill_victim_way][fill_index] <= 1'b0;
                    if (WAYS > 1)
                        replace_way[fill_index] <= fill_victim_way + 1'b1;
                    state <= ST_BYPASS_W_AW;
                end

                ST_BYPASS_R_REQ: begin
                    if (mem_arready)
                        state <= ST_BYPASS_R_WAIT;
                end

                ST_BYPASS_R_WAIT: begin
                    if (mem_rvalid && dc_rready)
                        state <= ST_IDLE;
                end

                ST_BYPASS_W_AW: begin
                    if (sc_cancel_reg)
                        state <= ST_RESP_DW;
                    else if (mem_awready)
                        state <= ST_BYPASS_W_W;
                end

                ST_BYPASS_W_W: begin
                    if (sc_cancel_reg)
                        state <= ST_RESP_DW;
                    else if (mem_wready)
                        state <= ST_BYPASS_W_B;
                end

                ST_BYPASS_W_B: begin
                    if (sc_cancel_reg)
                        state <= ST_RESP_DW;
                    else if (mem_bvalid && dc_bready)
                        state <= ST_IDLE;
                end

                ST_WB_AW: begin
                    if (mem_awready)
                        state <= ST_WB_W;
                end

                ST_WB_W: begin
                    if (mem_wready)
                        state <= ST_WB_B;
                end

                ST_WB_B: begin
                    if (mem_bvalid) begin
                        dirty_array[fill_victim_way][fill_index] <= 1'b0;
                        valid_array[fill_victim_way][fill_index] <= 1'b0;
                        if ((req_kind == REQ_DC_WRITE) && (req_wstrb_reg == 16'hFFFF))
                            state <= ST_INSTALL_WRITE;
                        else
                            state <= ST_REFILL_REQ;
                    end
                end

                ST_REFILL_REQ: begin
                    if (mem_arready)
                        state <= ST_REFILL_WAIT;
                end

                ST_REFILL_WAIT: begin
                    if (mem_rvalid) begin
                        if (inv_replay_reg || inv_matches_fill) begin
                            inv_replay_reg <= 1'b0;
                            state <= ST_REFILL_REQ;
                        end else begin
                            data_array[fill_victim_way][fill_index]  <= (req_kind == REQ_DC_WRITE)
                                                                       ? merge_line(mem_rdata, req_wdata_reg, req_wstrb_reg)
                                                                       : mem_rdata;
                            tag_array[fill_victim_way][fill_index]   <= fill_tag;
                            valid_array[fill_victim_way][fill_index] <= 1'b1;
                            dirty_array[fill_victim_way][fill_index] <= 1'b0;
                            if (WAYS > 1)
                                replace_way[fill_index] <= fill_victim_way + 1'b1;
                            if (req_kind == REQ_DC_WRITE)
                                state <= ST_BYPASS_W_AW;
                            else
                                state <= ST_LOOKUP;
                        end
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule

// ============================================================================
// Unified L3 Cache for L2 -> DRAM path
// ----------------------------------------------------------------------------
// Features
//   - single upper request port (already unified by L2)
//   - 128-bit cacheline
//   - write-back, write-allocate
//   - MMIO / uncached shared-DRAM bypass
//   - coherent window writes are absorbed by the shared L3 and written back
//     to DRAM on eviction, making the shared LLC the latest-data owner
//   - optional invalidate hook for future coherence snoop
// ----------------------------------------------------------------------------
// Notes
//   - used as the shared LLC under shared_l3_cache_dualport
//   - private L1/L2 coherent-window writes remain write-through into this LLC
//   - invalidate hook is local only; distributed coherence is still evolving
// ============================================================================

module l3cache #(
    parameter int CACHE_SIZE = 131072,
    parameter int WAYS       = 8,
    parameter int LINE_SIZE  = 16
) (
    input  logic         clk,
    input  logic         rst_n,

    // Upper cache / requester interface
    input  logic [63:0]  cpu_araddr,
    input  logic         cpu_arvalid,
    output logic         cpu_arready,
    output logic [127:0] cpu_rdata,
    output logic         cpu_rvalid,
    input  logic         cpu_rready,

    input  logic [63:0]  cpu_awaddr,
    input  logic         cpu_awvalid,
    output logic         cpu_awready,
    input  logic [127:0] cpu_wdata,
    input  logic [15:0]  cpu_wstrb,
    input  logic         cpu_wvalid,
    output logic         cpu_wready,
    output logic         cpu_bvalid,
    input  logic         cpu_bready,

    // Lower memory interface
    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready,

    // Local invalidate hook for future coherence
    input  logic         snp_inv_valid,
    input  logic [63:0]  snp_inv_addr,
    output logic         snp_inv_ready
);

    localparam int ENTRIES    = (CACHE_SIZE < LINE_SIZE) ? 1 : (CACHE_SIZE / LINE_SIZE);
    localparam int NUM_SETS   = (ENTRIES < WAYS) ? 1 : (ENTRIES / WAYS);
    localparam int INDEX_BITS = (NUM_SETS > 1) ? $clog2(NUM_SETS) : 1;
    localparam int WAY_BITS   = (WAYS > 1) ? $clog2(WAYS) : 1;
    localparam int TAG_BITS   = 60 - INDEX_BITS;

    typedef enum logic [4:0] {
        ST_IDLE,
        ST_LOOKUP,
        ST_RESP_R,
        ST_RESP_W,
        ST_INSTALL_WRITE,
        ST_BYPASS_R_REQ,
        ST_BYPASS_R_WAIT,
        ST_BYPASS_W_AW,
        ST_BYPASS_W_W,
        ST_BYPASS_W_B,
        ST_WB_AW,
        ST_WB_W,
        ST_WB_B,
        ST_REFILL_REQ,
        ST_REFILL_WAIT
    } state_e;

    typedef enum logic {
        REQ_READ,
        REQ_WRITE
    } req_e;

    state_e state;
    req_e   req_kind;

    logic [TAG_BITS-1:0] tag_array   [0:WAYS-1][0:NUM_SETS-1];
    logic                valid_array [0:WAYS-1][0:NUM_SETS-1];
    logic                dirty_array [0:WAYS-1][0:NUM_SETS-1];
    logic [127:0]        data_array  [0:WAYS-1][0:NUM_SETS-1];
    logic [WAY_BITS-1:0] replace_way [0:NUM_SETS-1];

    logic         cpu_wr_addr_valid;
    logic [63:0]  cpu_wr_addr_reg;

    logic [63:0]  req_addr_reg;
    logic [127:0] req_wdata_reg;
    logic [15:0]  req_wstrb_reg;

    logic [63:0]  req_line_addr;
    logic [INDEX_BITS-1:0] req_index;
    logic [TAG_BITS-1:0]   req_tag;
    logic [WAYS-1:0]       req_hit_way_oh;
    logic                  req_hit;
    logic [WAY_BITS-1:0]   req_hit_way;
    logic [127:0]          req_line_data;
    logic                  req_is_mmio;
    logic                  req_is_uncached;
    logic                  req_is_coherent;
    logic                  req_is_bypass;

    logic [WAY_BITS-1:0]   victim_way;
    logic                  victim_valid;
    logic                  victim_dirty;
    logic [63:0]           victim_addr;
    logic [127:0]          victim_data;

    logic [63:0]           fill_addr_reg;
    logic [INDEX_BITS-1:0] fill_index_reg;
    logic [TAG_BITS-1:0]   fill_tag_reg;
    logic [WAY_BITS-1:0]   fill_way_reg;

    logic [63:0]           wb_addr_reg;
    logic [127:0]          wb_data_reg;
    logic [INDEX_BITS-1:0] wb_index_reg;
    logic [WAY_BITS-1:0]   wb_way_reg;
    logic                  wb_is_snoop_reg;

    logic [127:0]          resp_rdata_reg;
    logic [63:0]           bypass_w_addr;

    logic [63:0]           snp_line_addr;
    logic [INDEX_BITS-1:0] snp_index;
    logic [TAG_BITS-1:0]   snp_tag;
    logic [WAYS-1:0]       snp_hit_way_oh;
    logic                  snp_hit;
    logic [WAY_BITS-1:0]   snp_hit_way;
    logic                  snp_dirty;
    logic [127:0]          snp_data;

    integer way, set;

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

    assign req_line_addr = {req_addr_reg[63:4], 4'b0};
    assign req_index     = req_line_addr[4 + INDEX_BITS - 1 : 4];
    assign req_tag       = req_line_addr[63 : 4 + INDEX_BITS];
    assign req_is_mmio   = (req_addr_reg[31:24] == 8'h60);
    assign req_is_uncached = ((req_addr_reg >= 64'h0000_0000_800F_0000) &&
                              (req_addr_reg <  64'h0000_0000_8010_0000)) ||
                             ((req_addr_reg >= 64'h0000_0000_000F_0000) &&
                              (req_addr_reg <  64'h0000_0000_0010_0000));
    assign req_is_coherent = ((req_addr_reg >= 64'h0000_0000_800E_0000) &&
                              (req_addr_reg <  64'h0000_0000_800F_0000)) ||
                             ((req_addr_reg >= 64'h0000_0000_000E_0000) &&
                              (req_addr_reg <  64'h0000_0000_000F_0000));
    assign req_is_bypass = req_is_mmio || req_is_uncached;

    always_comb begin
        req_hit_way_oh = '0;
        for (int w = 0; w < WAYS; w = w + 1)
            if (valid_array[w][req_index] && (tag_array[w][req_index] == req_tag))
                req_hit_way_oh[w] = 1'b1;
    end

    assign req_hit = |req_hit_way_oh;

    always_comb begin
        req_hit_way = '0;
        for (int w = 0; w < WAYS; w = w + 1)
            if (req_hit_way_oh[w])
                req_hit_way = WAY_BITS'(w);
    end

    assign req_line_data = data_array[req_hit_way][req_index];

    always_comb begin
        victim_way = replace_way[req_index];
        for (int w = 0; w < WAYS; w = w + 1) begin
            if (!valid_array[w][req_index])
                victim_way = WAY_BITS'(w);
        end
    end

    assign victim_valid = valid_array[victim_way][req_index];
    assign victim_dirty = victim_valid && dirty_array[victim_way][req_index];
    assign victim_addr  = {tag_array[victim_way][req_index], req_index, 4'b0};
    assign victim_data  = data_array[victim_way][req_index];

    assign snp_line_addr = {snp_inv_addr[63:4], 4'b0};
    assign snp_index     = snp_line_addr[4 + INDEX_BITS - 1 : 4];
    assign snp_tag       = snp_line_addr[63 : 4 + INDEX_BITS];

    always_comb begin
        snp_hit_way_oh = '0;
        for (int w = 0; w < WAYS; w = w + 1)
            if (valid_array[w][snp_index] && (tag_array[w][snp_index] == snp_tag))
                snp_hit_way_oh[w] = 1'b1;
    end

    assign snp_hit = |snp_hit_way_oh;

    always_comb begin
        snp_hit_way = '0;
        for (int w = 0; w < WAYS; w = w + 1)
            if (snp_hit_way_oh[w])
                snp_hit_way = WAY_BITS'(w);
    end

    assign snp_dirty = snp_hit && dirty_array[snp_hit_way][snp_index];
    assign snp_data  = data_array[snp_hit_way][snp_index];

    assign cpu_arready = (state == ST_IDLE) && !cpu_wr_addr_valid && !snp_inv_valid;
    assign cpu_awready = (state == ST_IDLE) && !cpu_wr_addr_valid && !snp_inv_valid;
    assign cpu_wready  = cpu_wr_addr_valid && (state == ST_IDLE) && !snp_inv_valid;
    assign snp_inv_ready = (state == ST_IDLE) && !cpu_wr_addr_valid;

    assign cpu_rvalid = (state == ST_RESP_R) || ((state == ST_BYPASS_R_WAIT) && mem_rvalid);
    assign cpu_bvalid = (state == ST_RESP_W) || ((state == ST_BYPASS_W_B) && mem_bvalid);
    assign cpu_rdata  = (state == ST_BYPASS_R_WAIT) ? mem_rdata : resp_rdata_reg;

    assign mem_arvalid = (state == ST_BYPASS_R_REQ) || (state == ST_REFILL_REQ);
    assign mem_araddr  = ((state == ST_BYPASS_R_REQ) || (state == ST_BYPASS_R_WAIT))
                         ? req_addr_reg : fill_addr_reg;
    assign mem_rready  = (state == ST_BYPASS_R_WAIT) || (state == ST_REFILL_WAIT);

    assign mem_awvalid = (state == ST_BYPASS_W_AW) || (state == ST_WB_AW);
    assign bypass_w_addr = req_is_bypass ? req_addr_reg : {req_addr_reg[63:4], 4'b0};
    assign mem_awaddr  = ((state == ST_BYPASS_W_AW) || (state == ST_BYPASS_W_W) || (state == ST_BYPASS_W_B))
                         ? bypass_w_addr : wb_addr_reg;
    assign mem_wvalid  = (state == ST_BYPASS_W_W) || (state == ST_WB_W);
    assign mem_wdata   = (state == ST_BYPASS_W_W) ? req_wdata_reg : wb_data_reg;
    assign mem_wstrb   = (state == ST_BYPASS_W_W) ? req_wstrb_reg : 16'hFFFF;
    assign mem_bready  = (state == ST_BYPASS_W_B) || (state == ST_WB_B);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state             <= ST_IDLE;
            req_kind          <= REQ_READ;
            cpu_wr_addr_valid <= 1'b0;
            cpu_wr_addr_reg   <= '0;
            req_addr_reg      <= '0;
            req_wdata_reg     <= '0;
            req_wstrb_reg     <= '0;
            fill_addr_reg     <= '0;
            fill_index_reg    <= '0;
            fill_tag_reg      <= '0;
            fill_way_reg      <= '0;
            wb_addr_reg       <= '0;
            wb_data_reg       <= '0;
            wb_index_reg      <= '0;
            wb_way_reg        <= '0;
            wb_is_snoop_reg   <= 1'b0;
            resp_rdata_reg    <= '0;
            for (set = 0; set < NUM_SETS; set = set + 1) begin
                replace_way[set] <= '0;
                for (way = 0; way < WAYS; way = way + 1) begin
                    tag_array[way][set]   <= '0;
                    valid_array[way][set] <= 1'b0;
                    dirty_array[way][set] <= 1'b0;
                    data_array[way][set]  <= '0;
                end
            end
        end else begin
            if ((state == ST_IDLE) && !cpu_wr_addr_valid && cpu_awvalid && !snp_inv_valid) begin
                cpu_wr_addr_valid <= 1'b1;
                cpu_wr_addr_reg   <= cpu_awaddr;
            end

            case (state)
                ST_IDLE: begin
                    if (snp_inv_valid && snp_inv_ready) begin
                        if (snp_hit) begin
                            if (snp_dirty) begin
                                wb_addr_reg     <= snp_line_addr;
                                wb_data_reg     <= snp_data;
                                wb_index_reg    <= snp_index;
                                wb_way_reg      <= snp_hit_way;
                                wb_is_snoop_reg <= 1'b1;
                                state           <= ST_WB_AW;
                            end else begin
                                valid_array[snp_hit_way][snp_index] <= 1'b0;
                                dirty_array[snp_hit_way][snp_index] <= 1'b0;
                            end
                        end
                    end else if (cpu_wr_addr_valid && cpu_wvalid) begin
                        req_kind          <= REQ_WRITE;
                        req_addr_reg      <= cpu_wr_addr_reg;
                        req_wdata_reg     <= cpu_wdata;
                        req_wstrb_reg     <= cpu_wstrb;
                        cpu_wr_addr_valid <= 1'b0;
                        state             <= ST_LOOKUP;
                    end else if (cpu_arvalid) begin
                        req_kind      <= REQ_READ;
                        req_addr_reg  <= cpu_araddr;
                        req_wdata_reg <= '0;
                        req_wstrb_reg <= '0;
                        state         <= ST_LOOKUP;
                    end
                end

                ST_LOOKUP: begin
                    if (req_is_bypass) begin
                        if (req_kind == REQ_READ)
                            state <= ST_BYPASS_R_REQ;
                        else
                            state <= ST_BYPASS_W_AW;
                    end else if (req_kind == REQ_WRITE) begin
                        if (req_hit) begin
                            data_array[req_hit_way][req_index]  <= merge_line(req_line_data, req_wdata_reg, req_wstrb_reg);
                            dirty_array[req_hit_way][req_index] <= 1'b1;
                            if (WAYS > 1)
                                replace_way[req_index] <= req_hit_way + 1'b1;
                            state <= ST_RESP_W;
                        end else begin
                            fill_addr_reg  <= req_line_addr;
                            fill_index_reg <= req_index;
                            fill_tag_reg   <= req_tag;
                            fill_way_reg   <= victim_way;
                            if (victim_dirty) begin
                                wb_addr_reg     <= victim_addr;
                                wb_data_reg     <= victim_data;
                                wb_index_reg    <= req_index;
                                wb_way_reg      <= victim_way;
                                wb_is_snoop_reg <= 1'b0;
                                state           <= ST_WB_AW;
                            end else if (req_wstrb_reg == 16'hFFFF) begin
                                state <= ST_INSTALL_WRITE;
                            end else begin
                                state <= ST_REFILL_REQ;
                            end
                        end
                    end else begin
                        if (req_hit) begin
                            resp_rdata_reg <= req_line_data;
                            if (WAYS > 1)
                                replace_way[req_index] <= req_hit_way + 1'b1;
                            state <= ST_RESP_R;
                        end else begin
                            fill_addr_reg  <= req_line_addr;
                            fill_index_reg <= req_index;
                            fill_tag_reg   <= req_tag;
                            fill_way_reg   <= victim_way;
                            if (victim_dirty) begin
                                wb_addr_reg     <= victim_addr;
                                wb_data_reg     <= victim_data;
                                wb_index_reg    <= req_index;
                                wb_way_reg      <= victim_way;
                                wb_is_snoop_reg <= 1'b0;
                                state           <= ST_WB_AW;
                            end else begin
                                state <= ST_REFILL_REQ;
                            end
                        end
                    end
                end

                ST_RESP_R: begin
                    if (cpu_rready)
                        state <= ST_IDLE;
                end

                ST_RESP_W: begin
                    if (cpu_bready)
                        state <= ST_IDLE;
                end

                ST_INSTALL_WRITE: begin
                    data_array[fill_way_reg][fill_index_reg]  <= req_wdata_reg;
                    tag_array[fill_way_reg][fill_index_reg]   <= fill_tag_reg;
                    valid_array[fill_way_reg][fill_index_reg] <= 1'b1;
                    dirty_array[fill_way_reg][fill_index_reg] <= 1'b1;
                    if (WAYS > 1)
                        replace_way[fill_index_reg] <= fill_way_reg + 1'b1;
                    state <= ST_RESP_W;
                end

                ST_BYPASS_R_REQ: begin
                    if (mem_arready)
                        state <= ST_BYPASS_R_WAIT;
                end

                ST_BYPASS_R_WAIT: begin
                    if (mem_rvalid && cpu_rready)
                        state <= ST_IDLE;
                end

                ST_BYPASS_W_AW: begin
                    if (mem_awready)
                        state <= ST_BYPASS_W_W;
                end

                ST_BYPASS_W_W: begin
                    if (mem_wready)
                        state <= ST_BYPASS_W_B;
                end

                ST_BYPASS_W_B: begin
                    if (mem_bvalid && cpu_bready)
                        state <= ST_IDLE;
                end

                ST_WB_AW: begin
                    if (mem_awready)
                        state <= ST_WB_W;
                end

                ST_WB_W: begin
                    if (mem_wready)
                        state <= ST_WB_B;
                end

                ST_WB_B: begin
                    if (mem_bvalid) begin
                        dirty_array[wb_way_reg][wb_index_reg] <= 1'b0;
                        valid_array[wb_way_reg][wb_index_reg] <= 1'b0;
                        if (wb_is_snoop_reg) begin
                            wb_is_snoop_reg <= 1'b0;
                            state <= ST_IDLE;
                        end else if ((req_kind == REQ_WRITE) && (req_wstrb_reg == 16'hFFFF)) begin
                            state <= ST_INSTALL_WRITE;
                        end else begin
                            state <= ST_REFILL_REQ;
                        end
                    end
                end

                ST_REFILL_REQ: begin
                    if (mem_arready)
                        state <= ST_REFILL_WAIT;
                end

                ST_REFILL_WAIT: begin
                    if (mem_rvalid) begin
                        if (req_kind == REQ_WRITE) begin
                            data_array[fill_way_reg][fill_index_reg]  <= merge_line(mem_rdata, req_wdata_reg, req_wstrb_reg);
                            dirty_array[fill_way_reg][fill_index_reg] <= 1'b1;
                            state <= ST_RESP_W;
                        end else begin
                            data_array[fill_way_reg][fill_index_reg]  <= mem_rdata;
                            dirty_array[fill_way_reg][fill_index_reg] <= 1'b0;
                            resp_rdata_reg <= mem_rdata;
                            state <= ST_RESP_R;
                        end
                        tag_array[fill_way_reg][fill_index_reg]   <= fill_tag_reg;
                        valid_array[fill_way_reg][fill_index_reg] <= 1'b1;
                        if (WAYS > 1)
                            replace_way[fill_index_reg] <= fill_way_reg + 1'b1;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
