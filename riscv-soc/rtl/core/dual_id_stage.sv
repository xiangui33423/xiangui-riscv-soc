// ============================================================================
// Dual-Issue ID Stage - Simplified
// ============================================================================

module dual_id_stage (
    input  logic [31:0] inst_0,
    input  logic [31:0] inst_1,
    input  logic        valid_0,
    input  logic        valid_1,

    output logic [4:0]  rs1_0, rs2_0, rd_0,
    output logic [4:0]  rs1_1, rs2_1, rd_1,
    output logic [31:0] imm_0, imm_1,
    output logic [3:0]  alu_op_0, alu_op_1,
    output logic        mem_op_0, mem_op_1,
    output logic        branch_0, branch_1,
    output logic        issue_dual
);

    assign rs1_0 = inst_0[19:15];
    assign rs2_0 = inst_0[24:20];
    assign rd_0 = inst_0[11:7];
    assign rs1_1 = inst_1[19:15];
    assign rs2_1 = inst_1[24:20];
    assign rd_1 = inst_1[11:7];

    assign imm_0 = {{20{inst_0[31]}}, inst_0[31:20]};
    assign imm_1 = {{20{inst_1[31]}}, inst_1[31:20]};

    assign alu_op_0 = inst_0[14:12] == 3'b000 ? 4'h0 : 4'h1;
    assign alu_op_1 = inst_1[14:12] == 3'b000 ? 4'h0 : 4'h1;

    assign mem_op_0 = (inst_0[6:0] == 7'b0000011) || (inst_0[6:0] == 7'b0100011);
    assign mem_op_1 = (inst_1[6:0] == 7'b0000011) || (inst_1[6:0] == 7'b0100011);

    assign branch_0 = (inst_0[6:0] == 7'b1100011);
    assign branch_1 = (inst_1[6:0] == 7'b1100011);

    issue_logic u_issue (
        .inst0(inst_0), .inst1(inst_1),
        .rs1_0(rs1_0), .rs2_0(rs2_0), .rd_0(rd_0),
        .rs1_1(rs1_1), .rs2_1(rs2_1), .rd_1(rd_1),
        .mem_op_0(mem_op_0), .mem_op_1(mem_op_1),
        .branch_0(branch_0), .branch_1(branch_1),
        .system_0(1'b0), .system_1(1'b0),
        .issue_dual(issue_dual), .stall_inst1()
    );

endmodule
