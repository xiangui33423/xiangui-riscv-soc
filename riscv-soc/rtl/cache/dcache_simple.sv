// ============================================================================
// Simple Data Cache
// ----------------------------------------------------------------------------
// Read cache with write-through + invalidate policy.
//
// Design goal here is compatibility with the current RV64 LSU and simulation
// memory model:
//   - read hit:  return cached 128-bit aligned line immediately
//   - read miss: pass request through to memory; fill cache on response
//   - write:     pass through directly; invalidate matching cached line
//
// This keeps the external handshake behavior close to the original uncached
// memory path while still reconnecting a functional D-cache.
// ============================================================================

module dcache_simple #(
    parameter int CACHE_SIZE = 4096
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
    output logic         cpu_awready,
    input  logic [127:0] cpu_wdata,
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
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready
);

    localparam int LINE_BYTES = 16;
    localparam int ENTRIES    = (CACHE_SIZE < LINE_BYTES) ? 1 : (CACHE_SIZE / LINE_BYTES);
    localparam int INDEX_BITS = (ENTRIES > 1) ? $clog2(ENTRIES) : 1;
    localparam int KEY_BITS   = 60;  // line-aligned key = addr[63:4]
    localparam int TAG_BITS   = KEY_BITS - INDEX_BITS;

    logic                valid_array [0:ENTRIES-1];
    logic [TAG_BITS-1:0] tag_array   [0:ENTRIES-1];
    logic [127:0]        data_array  [0:ENTRIES-1];

    logic [KEY_BITS-1:0] read_key;
    logic [INDEX_BITS-1:0] read_index;
    logic [TAG_BITS-1:0] read_tag;
    logic                read_hit;
    logic                read_mmio;

    logic [KEY_BITS-1:0] write_key;
    logic [INDEX_BITS-1:0] write_index;
    logic [TAG_BITS-1:0] write_tag;
    logic                write_mmio;

    integer i;

    assign read_key   = cpu_araddr[63:4];
    assign read_index = read_key[INDEX_BITS-1:0];
    assign read_tag   = read_key[KEY_BITS-1:INDEX_BITS];
    assign read_mmio  = (cpu_araddr[31:24] == 8'h60);
    assign read_hit   = !read_mmio &&
                        valid_array[read_index] &&
                        (tag_array[read_index] == read_tag);

    assign write_key   = cpu_awaddr[63:4];
    assign write_index = write_key[INDEX_BITS-1:0];
    assign write_tag   = write_key[KEY_BITS-1:INDEX_BITS];
    assign write_mmio  = (cpu_awaddr[31:24] == 8'h60);

    // Read path
    assign cpu_arready = 1'b1;
    assign mem_araddr  = {cpu_araddr[63:4], 4'b0};
    assign mem_arvalid = cpu_arvalid && !read_hit;
    assign mem_rready  = cpu_rready;
    assign cpu_rdata   = read_hit ? data_array[read_index] : mem_rdata;
    assign cpu_rvalid  = cpu_arvalid && (read_hit || mem_rvalid);

    // Write path
    assign cpu_awready = 1'b1;
    assign cpu_wready  = 1'b1;
    assign mem_awaddr  = {cpu_awaddr[63:4], 4'b0};
    assign mem_awvalid = cpu_awvalid;
    assign mem_wdata   = cpu_wdata;
    assign mem_wvalid  = cpu_wvalid;
    assign mem_bready  = cpu_bready;
    assign cpu_bvalid  = mem_bvalid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < ENTRIES; i = i + 1) begin
                valid_array[i] <= 1'b0;
                tag_array[i]   <= '0;
                data_array[i]  <= 128'h0;
            end
        end else begin
            // Fill on completed read miss
            if (cpu_arvalid && !read_mmio && !read_hit && mem_rvalid) begin
                valid_array[read_index] <= 1'b1;
                tag_array[read_index]   <= read_tag;
                data_array[read_index]  <= mem_rdata;
            end

            // Invalidate on any write to the same cached line
            if (!write_mmio &&
                cpu_awvalid && cpu_wvalid &&
                valid_array[write_index] && (tag_array[write_index] == write_tag)) begin
                valid_array[write_index] <= 1'b0;
            end
        end
    end

endmodule
