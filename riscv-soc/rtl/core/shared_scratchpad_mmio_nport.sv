// ============================================================================
// Shared Scratchpad MMIO - simple N-port shared memory for multi-core tests
// ----------------------------------------------------------------------------
// Register map:
//   0x00 .. 0xFC : 64 x 32-bit words
// ----------------------------------------------------------------------------
// This block is intended for multi-node simulation, providing a tiny shared
// memory window that can be accessed by multiple CPU nodes concurrently.
// ============================================================================

module shared_scratchpad_mmio_nport #(
    parameter int WORDS = 64,
    parameter int NUM_PORTS = 16
)(
    input  logic                    clk,
    input  logic                    rst_n,

    input  logic [NUM_PORTS-1:0]    rd_req,
    input  logic [31:0]             rd_addr [NUM_PORTS],
    output logic [31:0]             rd_data [NUM_PORTS],
    output logic [NUM_PORTS-1:0]    rd_ack,

    input  logic [NUM_PORTS-1:0]    wr_req,
    input  logic [31:0]             wr_addr [NUM_PORTS],
    input  logic [31:0]             wr_data [NUM_PORTS],
    output logic [NUM_PORTS-1:0]    wr_ack
);

    localparam int IDX_W = (WORDS <= 1) ? 1 : $clog2(WORDS);

    logic [31:0] mem [0:WORDS-1];
    integer i;
    integer p;

    function automatic [IDX_W-1:0] word_index(input logic [31:0] addr);
        begin
            word_index = addr[IDX_W+1:2];
        end
    endfunction

    generate
        genvar g;
        for (g = 0; g < NUM_PORTS; g++) begin : gen_ports
            assign rd_data[g] = mem[word_index(rd_addr[g])];
        end
    endgenerate

    assign rd_ack = rd_req;
    assign wr_ack = wr_req;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < WORDS; i = i + 1)
                mem[i] <= 32'h0;
        end else begin
            for (p = 0; p < NUM_PORTS; p = p + 1)
                if (wr_req[p])
                    mem[word_index(wr_addr[p])] <= wr_data[p];
        end
    end

endmodule
