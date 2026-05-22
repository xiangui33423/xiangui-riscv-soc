// ============================================================================
// Atomic Unit - A Extension Support
// ============================================================================

module atomic_unit (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic [2:0]  atomic_op,
    input  logic        atomic_req,
    output logic [31:0] rdata,
    output logic        ack,

    output logic [31:0] mem_addr,
    output logic [31:0] mem_wdata,
    output logic        mem_we,
    output logic        mem_req,
    input  logic [31:0] mem_rdata,
    input  logic        mem_ack
);

    logic [31:0] reserved_addr;
    logic reserved_valid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reserved_valid <= 1'b0;
            reserved_addr <= 32'h0;
        end else if (atomic_req && atomic_op == 3'b010) begin
            reserved_addr <= addr;
            reserved_valid <= 1'b1;
        end else if (atomic_req && atomic_op == 3'b011) begin
            reserved_valid <= 1'b0;
        end
    end

    assign mem_addr = addr;
    assign mem_req = atomic_req;
    assign mem_we = (atomic_op == 3'b011) || (atomic_op == 3'b001);
    assign mem_wdata = (atomic_op == 3'b011) ? (reserved_valid && addr == reserved_addr ? wdata : mem_rdata) : wdata;
    assign rdata = (atomic_op == 3'b011) ? {31'h0, !(reserved_valid && addr == reserved_addr)} : mem_rdata;
    assign ack = mem_ack;

endmodule
