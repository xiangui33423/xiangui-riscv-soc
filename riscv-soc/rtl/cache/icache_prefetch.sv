// ============================================================================
// RV64 Instruction Cache with Exact-Window Prefetch
// ----------------------------------------------------------------------------
// The RV64 frontend in this repo requests a 128-bit window starting exactly at
// PC. To stay compatible, this cache stores exact 16-byte windows keyed by
// addr[63:2] and adds a single-entry sequential prefetch buffer.
// ============================================================================

module icache_prefetch #(
    parameter int CACHE_SIZE = 4096
) (
    input  logic         clk,
    input  logic         rst_n,

    // CPU side
    input  logic [63:0]  cpu_addr,
    input  logic         cpu_valid,
    output logic [127:0] cpu_rdata,
    output logic         cpu_ready,

    // Optional flush hint (branch redirect); only used to drop stale prefetch
    input  logic         flush,

    // Memory side
    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready
);

    localparam int ENTRY_BYTES = 16;
    localparam int ENTRIES     = (CACHE_SIZE < ENTRY_BYTES) ? 1 : (CACHE_SIZE / ENTRY_BYTES);
    localparam int INDEX_BITS  = (ENTRIES > 1) ? $clog2(ENTRIES) : 1;
    localparam int KEY_BITS    = 62; // addr[63:2]
    localparam int TAG_BITS    = KEY_BITS - INDEX_BITS;

    typedef enum logic [2:0] {
        ST_IDLE,
        ST_DEMAND_REQ,
        ST_DEMAND_WAIT,
        ST_PREFETCH_REQ,
        ST_PREFETCH_WAIT
    } state_e;

    state_e state;

    logic                valid_array [0:ENTRIES-1];
    logic [TAG_BITS-1:0] tag_array   [0:ENTRIES-1];
    logic [127:0]        data_array  [0:ENTRIES-1];

    logic [63:0]  demand_addr_reg;
    logic [63:0]  prefetch_addr_reg;
    logic         issue_prefetch_after_resp;

    logic         pb_valid;
    logic [63:0]  pb_addr;
    logic [127:0] pb_data;

    logic [KEY_BITS-1:0] lookup_key;
    logic [INDEX_BITS-1:0] lookup_index;
    logic [TAG_BITS-1:0] lookup_tag;
    logic lookup_hit;

    logic [KEY_BITS-1:0] pb_key;
    logic pb_hit;
    logic inflight_pf_match;
    logic demand_resp_match;
    logic pf_resp_match;

    integer i;

    assign lookup_key   = cpu_addr[63:2];
    assign lookup_index = lookup_key[INDEX_BITS-1:0];
    assign lookup_tag   = lookup_key[KEY_BITS-1:INDEX_BITS];
    assign lookup_hit   = valid_array[lookup_index] && (tag_array[lookup_index] == lookup_tag);

    assign pb_key = pb_addr[63:2];
    assign pb_hit = pb_valid && (pb_key == lookup_key);

    assign inflight_pf_match = ((state == ST_PREFETCH_REQ) || (state == ST_PREFETCH_WAIT)) &&
                               (prefetch_addr_reg[63:2] == cpu_addr[63:2]);
    assign demand_resp_match = (state == ST_DEMAND_WAIT) && mem_rvalid &&
                               (demand_addr_reg[63:2] == cpu_addr[63:2]);
    assign pf_resp_match     = (state == ST_PREFETCH_WAIT) && mem_rvalid &&
                               (prefetch_addr_reg[63:2] == cpu_addr[63:2]);

    assign cpu_rdata = lookup_hit       ? data_array[lookup_index] :
                       pb_hit           ? pb_data :
                       (demand_resp_match || pf_resp_match) ? mem_rdata :
                       128'h0;

    assign cpu_ready = cpu_valid && (
                       lookup_hit ||
                       pb_hit ||
                       demand_resp_match ||
                       pf_resp_match
                       );

    assign mem_rready = (state == ST_DEMAND_WAIT) || (state == ST_PREFETCH_WAIT);
    assign mem_arvalid = (state == ST_DEMAND_REQ) || (state == ST_PREFETCH_REQ);
    assign mem_araddr  = (state == ST_DEMAND_REQ) ? demand_addr_reg : prefetch_addr_reg;

    function automatic logic cache_has_addr(input [63:0] addr_q);
        logic [KEY_BITS-1:0] key_q;
        logic [INDEX_BITS-1:0] idx_q;
        logic [TAG_BITS-1:0] tag_q;
        begin
            key_q = addr_q[63:2];
            idx_q = key_q[INDEX_BITS-1:0];
            tag_q = key_q[KEY_BITS-1:INDEX_BITS];
            cache_has_addr = valid_array[idx_q] && (tag_array[idx_q] == tag_q);
        end
    endfunction

    function automatic logic can_prefetch_addr(input [63:0] addr_q);
        begin
            can_prefetch_addr = !cache_has_addr(addr_q) &&
                                !(pb_valid && (pb_addr[63:2] == addr_q[63:2])) &&
                                !(((state == ST_PREFETCH_REQ) || (state == ST_PREFETCH_WAIT)) &&
                                  (prefetch_addr_reg[63:2] == addr_q[63:2]));
        end
    endfunction

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            demand_addr_reg <= '0;
            prefetch_addr_reg <= '0;
            issue_prefetch_after_resp <= 1'b0;
            pb_valid <= 1'b0;
            pb_addr  <= '0;
            pb_data  <= '0;
            for (i = 0; i < ENTRIES; i = i + 1) begin
                valid_array[i] <= 1'b0;
                tag_array[i]   <= '0;
                data_array[i]  <= '0;
            end
        end else begin
            if (flush)
                pb_valid <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (cpu_valid) begin
                        if (lookup_hit) begin
                            // no-op
                        end else if (pb_hit) begin
                            valid_array[lookup_index] <= 1'b1;
                            tag_array[lookup_index]   <= lookup_tag;
                            data_array[lookup_index]  <= pb_data;
                            pb_valid <= 1'b0;
                            if (can_prefetch_addr(pb_addr + 64'd8)) begin
                                prefetch_addr_reg <= pb_addr + 64'd8;
                                state <= ST_PREFETCH_REQ;
                            end
                        end else begin
                            demand_addr_reg <= cpu_addr;
                            issue_prefetch_after_resp <= can_prefetch_addr(cpu_addr + 64'd8);
                            state <= ST_DEMAND_REQ;
                        end
                    end
                end

                ST_DEMAND_REQ: begin
                    if (mem_arready)
                        state <= ST_DEMAND_WAIT;
                end

                ST_DEMAND_WAIT: begin
                    if (mem_rvalid) begin
                        valid_array[demand_addr_reg[INDEX_BITS+1:2]] <= 1'b1;
                        tag_array[demand_addr_reg[INDEX_BITS+1:2]]   <= demand_addr_reg[63:INDEX_BITS+2];
                        data_array[demand_addr_reg[INDEX_BITS+1:2]]  <= mem_rdata;
                        if (issue_prefetch_after_resp) begin
                            prefetch_addr_reg <= demand_addr_reg + 64'd8;
                            state <= ST_PREFETCH_REQ;
                        end else begin
                            state <= ST_IDLE;
                        end
                    end
                end

                ST_PREFETCH_REQ: begin
                    if (mem_arready) begin
                        state <= ST_PREFETCH_WAIT;
                    end else if (cpu_valid && !lookup_hit && !pb_hit && !inflight_pf_match) begin
                        // Safe to cancel only before the AXI handshake happens.
                        demand_addr_reg <= cpu_addr;
                        issue_prefetch_after_resp <= can_prefetch_addr(cpu_addr + 64'd8);
                        state <= ST_DEMAND_REQ;
                    end
                end

                ST_PREFETCH_WAIT: begin
                    if (mem_rvalid) begin
                        if (cpu_valid && inflight_pf_match) begin
                            valid_array[prefetch_addr_reg[INDEX_BITS+1:2]] <= 1'b1;
                            tag_array[prefetch_addr_reg[INDEX_BITS+1:2]]   <= prefetch_addr_reg[63:INDEX_BITS+2];
                            data_array[prefetch_addr_reg[INDEX_BITS+1:2]]  <= mem_rdata;
                            pb_valid <= 1'b0;
                            if (can_prefetch_addr(prefetch_addr_reg + 64'd8)) begin
                                prefetch_addr_reg <= prefetch_addr_reg + 64'd8;
                                state <= ST_PREFETCH_REQ;
                            end else begin
                                state <= ST_IDLE;
                            end
                        end else begin
                            pb_valid <= !flush;
                            pb_addr  <= prefetch_addr_reg;
                            pb_data  <= mem_rdata;
                            if (cpu_valid && !lookup_hit && !pb_hit) begin
                                demand_addr_reg <= cpu_addr;
                                issue_prefetch_after_resp <= can_prefetch_addr(cpu_addr + 64'd8);
                                state <= ST_DEMAND_REQ;
                            end else begin
                                state <= ST_IDLE;
                            end
                        end
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
