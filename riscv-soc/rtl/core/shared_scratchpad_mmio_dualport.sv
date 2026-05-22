// ============================================================================
// Shared Scratchpad MMIO - simple dual-port shared memory for multi-core tests
// ----------------------------------------------------------------------------
// Register map:
//   0x00 .. 0xFC : shared scratchpad words
// ----------------------------------------------------------------------------
// This block is intended for multi-node simulation, providing a tiny shared
// memory window that can be accessed by two CPU nodes concurrently.
// ============================================================================

module shared_scratchpad_mmio_dualport #(
    parameter int WORDS = 64
)(
    input  logic        clk,
    input  logic        rst_n,

    input  logic        a_rd_req,
    input  logic [31:0] a_rd_addr,
    output logic [31:0] a_rd_data,
    output logic        a_rd_ack,
    input  logic        a_wr_req,
    input  logic [31:0] a_wr_addr,
    input  logic [31:0] a_wr_data,
    output logic        a_wr_ack,

    input  logic        b_rd_req,
    input  logic [31:0] b_rd_addr,
    output logic [31:0] b_rd_data,
    output logic        b_rd_ack,
    input  logic        b_wr_req,
    input  logic [31:0] b_wr_addr,
    input  logic [31:0] b_wr_data,
    output logic        b_wr_ack
);

    localparam int IDX_W = (WORDS <= 1) ? 1 : $clog2(WORDS);
    logic [31:0] mem [0:WORDS-1];
    integer i;
    wire [IDX_W-1:0] a_rd_idx = a_rd_addr[IDX_W+1:2];
    wire [IDX_W-1:0] a_wr_idx = a_wr_addr[IDX_W+1:2];
    wire [IDX_W-1:0] b_rd_idx = b_rd_addr[IDX_W+1:2];
    wire [IDX_W-1:0] b_wr_idx = b_wr_addr[IDX_W+1:2];

    assign a_rd_data = mem[a_rd_idx];
    assign b_rd_data = mem[b_rd_idx];
    assign a_rd_ack  = a_rd_req;
    assign a_wr_ack  = a_wr_req;
    assign b_rd_ack  = b_rd_req;
    assign b_wr_ack  = b_wr_req;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < WORDS; i = i + 1)
                mem[i] <= 32'h0;
        end else begin
            if (a_wr_req)
                mem[a_wr_idx] <= a_wr_data;
            if (b_wr_req)
                mem[b_wr_idx] <= b_wr_data;
        end
    end

endmodule
