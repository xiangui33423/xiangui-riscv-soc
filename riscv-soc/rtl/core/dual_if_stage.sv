// ============================================================================
// Dual-Issue IF Stage - Simplified
// ============================================================================

module dual_if_stage (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] branch_target,
    input  logic        branch_taken,

    output logic [31:0] pc_0,
    output logic [31:0] pc_1,
    output logic [31:0] inst_0,
    output logic [31:0] inst_1,
    output logic        valid_0,
    output logic        valid_1,

    output logic [31:0] icache_addr,
    output logic        icache_req,
    input  logic [63:0] icache_data,
    input  logic        icache_ack
);

    logic [31:0] pc_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc_reg <= 32'h0;
        else if (branch_taken) pc_reg <= branch_target;
        else if (icache_ack) pc_reg <= pc_reg + 8;
    end

    assign pc_0 = pc_reg;
    assign pc_1 = pc_reg + 4;
    assign inst_0 = icache_data[31:0];
    assign inst_1 = icache_data[63:32];
    assign valid_0 = icache_ack;
    assign valid_1 = icache_ack && !branch_taken;
    assign icache_addr = pc_reg;
    assign icache_req = 1'b1;

endmodule
