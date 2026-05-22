// ============================================================================
// Dual ALU - Two parallel ALUs for superscalar
// ============================================================================

module dual_alu (
    input  logic [31:0] operand_a0,
    input  logic [31:0] operand_b0,
    input  logic [3:0]  alu_op0,
    output logic [31:0] result0,

    input  logic [31:0] operand_a1,
    input  logic [31:0] operand_b1,
    input  logic [3:0]  alu_op1,
    output logic [31:0] result1
);

    always_comb begin
        case (alu_op0)
            4'h0: result0 = operand_a0 + operand_b0;
            4'h1: result0 = operand_a0 - operand_b0;
            4'h2: result0 = operand_a0 & operand_b0;
            4'h3: result0 = operand_a0 | operand_b0;
            4'h4: result0 = operand_a0 ^ operand_b0;
            4'h5: result0 = operand_a0 << operand_b0[4:0];
            4'h6: result0 = operand_a0 >> operand_b0[4:0];
            4'h7: result0 = $signed(operand_a0) >>> operand_b0[4:0];
            default: result0 = 32'h0;
        endcase
    end

    always_comb begin
        case (alu_op1)
            4'h0: result1 = operand_a1 + operand_b1;
            4'h1: result1 = operand_a1 - operand_b1;
            4'h2: result1 = operand_a1 & operand_b1;
            4'h3: result1 = operand_a1 | operand_b1;
            4'h4: result1 = operand_a1 ^ operand_b1;
            4'h5: result1 = operand_a1 << operand_b1[4:0];
            4'h6: result1 = operand_a1 >> operand_b1[4:0];
            4'h7: result1 = $signed(operand_a1) >>> operand_b1[4:0];
            default: result1 = 32'h0;
        endcase
    end

endmodule
