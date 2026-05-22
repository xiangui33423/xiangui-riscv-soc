// GPU Shared Memory - Fast on-chip memory for thread communication
module gpu_shared_mem
    import gpu_pkg::*;
(
    input  logic clk,
    input  logic rst_n,

    // Port A (read/write)
    input  logic [11:0] addr_a,
    input  logic [31:0] wdata_a,
    input  logic        we_a,
    output logic [31:0] rdata_a,

    // Port B (read/write)
    input  logic [11:0] addr_b,
    input  logic [31:0] wdata_b,
    input  logic        we_b,
    output logic [31:0] rdata_b
);

    logic [31:0] mem [0:(SHARED_MEM_SIZE/4)-1];

    // Port A
    always_ff @(posedge clk) begin
        if (we_a) mem[addr_a[11:2]] <= wdata_a;
        rdata_a <= mem[addr_a[11:2]];
    end

    // Port B
    always_ff @(posedge clk) begin
        if (we_b) mem[addr_b[11:2]] <= wdata_b;
        rdata_b <= mem[addr_b[11:2]];
    end

endmodule
