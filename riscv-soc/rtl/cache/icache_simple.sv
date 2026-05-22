// ============================================================================
// Simple Instruction Cache
// ----------------------------------------------------------------------------
// Caches exact 128-bit fetch windows. On a miss, the current request is simply
// forwarded to memory and the response is filled into the cache when available.
// This preserves the original front-end timing in the current CoreMark bench.
// ============================================================================

module icache_simple #(
    parameter int CACHE_SIZE = 4096
) (
    input  logic         clk,
    input  logic         rst_n,

    // CPU side
    input  logic [63:0]  cpu_addr,
    input  logic         cpu_valid,
    output logic [127:0] cpu_rdata,
    output logic         cpu_ready,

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
    localparam int KEY_BITS    = 62;  // key = addr[63:2], exact 16B fetch window
    localparam int TAG_BITS    = KEY_BITS - INDEX_BITS;

    logic                 valid_array [0:ENTRIES-1];
    logic [TAG_BITS-1:0]  tag_array   [0:ENTRIES-1];
    logic [127:0]         data_array  [0:ENTRIES-1];

    logic [KEY_BITS-1:0]  lookup_key;
    logic [INDEX_BITS-1:0] lookup_index;
    logic [TAG_BITS-1:0]  lookup_tag;
    logic                 lookup_hit;

    integer i;

    assign lookup_key   = cpu_addr[63:2];
    assign lookup_index = lookup_key[INDEX_BITS-1:0];
    assign lookup_tag   = lookup_key[KEY_BITS-1:INDEX_BITS];
    assign lookup_hit   = valid_array[lookup_index] && (tag_array[lookup_index] == lookup_tag);

    assign mem_araddr  = cpu_addr;
    assign mem_arvalid = cpu_valid && !lookup_hit;
    assign mem_rready  = 1'b1;

    assign cpu_rdata = lookup_hit ? data_array[lookup_index] : mem_rdata;
    assign cpu_ready = cpu_valid && (lookup_hit || mem_rvalid);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < ENTRIES; i = i + 1) begin
                valid_array[i] <= 1'b0;
                tag_array[i]   <= '0;
                data_array[i]  <= 128'h0;
            end
        end else if (cpu_valid && !lookup_hit && mem_rvalid) begin
            valid_array[lookup_index] <= 1'b1;
            tag_array[lookup_index]   <= lookup_tag;
            data_array[lookup_index]  <= mem_rdata;
        end
    end

endmodule
