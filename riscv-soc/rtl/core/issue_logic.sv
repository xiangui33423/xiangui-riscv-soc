// ============================================================================
// Issue Logic - Dual-issue superscalar
// ============================================================================

module issue_logic (
    input  logic [31:0] inst0,
    input  logic [31:0] inst1,
    input  logic [4:0]  rs1_0,
    input  logic [4:0]  rs2_0,
    input  logic [4:0]  rd_0,
    input  logic [4:0]  rs1_1,
    input  logic [4:0]  rs2_1,
    input  logic [4:0]  rd_1,
    input  logic        mem_op_0,
    input  logic        mem_op_1,
    input  logic        branch_0,
    input  logic        branch_1,
    input  logic        system_0,
    input  logic        system_1,
    output logic        issue_dual,
    output logic        stall_inst1
);

    logic raw_hazard, waw_hazard, struct_hazard;
    logic jump_0;
    logic jump_1;
    logic bypassable_0;
    logic safe_waw_0;
    logic raw_rs1_hazard, raw_rs2_hazard;
    logic div_op_0, div_op_1;

    assign raw_rs1_hazard = (rs1_1 == rd_0 && rd_0 != 5'h0);
    assign raw_rs2_hazard = (rs2_1 == rd_0 && rd_0 != 5'h0);
    assign jump_0        = branch_0 && ((inst0[6:0] == 7'b1101111) || (inst0[6:0] == 7'b1100111));
    assign jump_1        = branch_1 && ((inst1[6:0] == 7'b1101111) || (inst1[6:0] == 7'b1100111));
    assign bypassable_0  = (rd_0 != 5'h0) && !mem_op_0 && !branch_0 && !system_0;
    assign safe_waw_0    = (rd_1 == rd_0 && rd_0 != 5'h0) && bypassable_0 &&
                           (!branch_1 || jump_1);
    assign waw_hazard    = (rd_1 == rd_0 && rd_0 != 5'h0) && !safe_waw_0;
    assign div_op_0      = ((inst0[6:0] == 7'b0110011) || (inst0[6:0] == 7'b0111011)) &&
                           (inst0[31:25] == 7'b0000001) && inst0[14];
    assign div_op_1      = ((inst1[6:0] == 7'b0110011) || (inst1[6:0] == 7'b0111011)) &&
                           (inst1[31:25] == 7'b0000001) && inst1[14];

    // Same-bundle lane0->lane1 bypass is only supported for simple ALU-style
    // producers in lane 0. Loads, control-flow, and system ops still serialize.
    assign raw_hazard = (raw_rs1_hazard || raw_rs2_hazard) && !bypassable_0;
    // Current core still has a single LSU and single control redirect path.
    // Lane 1 must therefore stay a simple ALU op. We can, however, pair a
    // conditional branch in lane 0 with that ALU op because lane 1 already
    // gets squashed on a taken branch and can retire normally when the branch
    // is not taken.
    assign struct_hazard = mem_op_1 || jump_0 || system_0 || system_1 ||
                           div_op_0 || div_op_1 ||
                           (branch_1 && (branch_0 || system_0 || div_op_0));

    assign issue_dual = !raw_hazard && !waw_hazard && !struct_hazard;
    assign stall_inst1 = !issue_dual;

endmodule
