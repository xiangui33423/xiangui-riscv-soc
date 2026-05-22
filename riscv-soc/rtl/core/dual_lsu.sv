// ============================================================================
// Dual LSU - Two parallel Load/Store Units
// ============================================================================

module dual_lsu (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr0,
    input  logic [31:0] wdata0,
    input  logic        we0,
    input  logic        req0,
    output logic [31:0] rdata0,
    output logic        ack0,

    input  logic [31:0] addr1,
    input  logic [31:0] wdata1,
    input  logic        we1,
    input  logic        req1,
    output logic [31:0] rdata1,
    output logic        ack1,

    output logic [31:0] mem_addr,
    output logic [31:0] mem_wdata,
    output logic        mem_we,
    output logic        mem_req,
    input  logic [31:0] mem_rdata,
    input  logic        mem_ack
);

    logic bank_conflict;
    assign bank_conflict = req0 && req1 && (addr0[2] == addr1[2]);

    assign mem_addr = req0 ? addr0 : addr1;
    assign mem_wdata = req0 ? wdata0 : wdata1;
    assign mem_we = req0 ? we0 : we1;
    assign mem_req = req0 || (req1 && !bank_conflict);
    assign rdata0 = mem_rdata;
    assign rdata1 = mem_rdata;
    assign ack0 = req0 && mem_ack;
    assign ack1 = req1 && mem_ack && !bank_conflict;

endmodule
