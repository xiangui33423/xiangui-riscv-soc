// ============================================================================
// Execute (EX) Stage
// ============================================================================
// Description: Performs ALU operations, branch evaluation, and forwarding
// ============================================================================

import riscv32i_pkg::*;

module ex_stage #(
    parameter ENABLE_FORWARDING = 1
) (
    input  logic        clk,
    input  logic        rst_n,

    // Inputs from ID/EX pipeline registers
    input  logic [31:0] id_ex_pc,
    input  logic [31:0] id_ex_rs1_data,
    input  logic [31:0] id_ex_rs2_data,
    input  logic [31:0] id_ex_imm,
    input  logic [3:0]  id_ex_alu_op,
    input  logic        id_ex_m_ext,
    input  logic [2:0]  id_ex_m_op,
    input  logic        id_ex_alu_src,
    input  logic        id_ex_branch,
    input  logic        id_ex_jump,
    input  logic        id_ex_valid,

    // BTB prediction signals (from IF/ID pipeline register)
    input  logic        if_pred_taken,     // Prediction made by BTB for this branch
    input  logic [31:0] if_pred_target,    // Predicted target

    // Forwarding inputs
    input  logic [1:0]  forward_a,
    input  logic [1:0]  forward_b,
    input  logic [31:0] ex_mem_alu_result,
    input  logic [31:0] wb_data,

    // Outputs
    output logic [31:0] alu_result,
    output logic [31:0] rs2_forwarded_ex,  // Forwarded rs2 for SW/SB/SH instructions
    output logic [31:0] branch_target,
    output logic        branch_taken,
    output logic [31:0] jump_target,
    output logic        jump,
    output logic        ex_busy,
    output logic        ex_result_valid,

    // BTB update signals
    output logic [31:0] btb_ex_pc,         // PC of resolved branch
    output logic        btb_ex_is_branch,  // Is this a branch instruction?
    output logic        btb_ex_taken,      // Actual branch result
    output logic [31:0] btb_ex_target,     // Actual branch target
    output logic        btb_ex_valid,      // EX result is valid

    // Prediction verification
    output logic        btb_pred_mismatch  // Prediction mismatch (for flush control)
);

    // ========================================================================
    // Forwarding MUXes 
    // ========================================================================

    logic [31:0] operand_a;
    logic [31:0] operand_b;
    logic [31:0] m_operand_b;
    logic [31:0] operand_b_forwarded;

    // Operand A forwarding
    always_comb begin
        case (forward_a)
            2'b00:   operand_a = id_ex_rs1_data;           // No forwarding
            2'b10:   operand_a = ex_mem_alu_result;        // Forward from EX/MEM
            2'b01:   operand_a = wb_data;                  // Forward from MEM/WB
            default: operand_a = id_ex_rs1_data;
        endcase

    end

    // Operand B forwarding (before ALU source mux)
    always_comb begin
        case (forward_b)
            2'b00:   operand_b_forwarded = id_ex_rs2_data;
            2'b10:   operand_b_forwarded = ex_mem_alu_result;
            2'b01:   operand_b_forwarded = wb_data;
            default: operand_b_forwarded = id_ex_rs2_data;
        endcase

        // Debug: Track operand_b forwarding for all cases
        // $display("[EX] Forwarding operand_b: forward_b=%0d, id_ex_rs2_data=0x%08x, ex_mem_alu=0x%08x, wb_data=0x%08x, result=0x%08x",
        //          forward_b, id_ex_rs2_data, ex_mem_alu_result, wb_data, operand_b_forwarded);
    end

    // ALU source selection (register or immediate)
    assign operand_b = id_ex_alu_src ? id_ex_imm : operand_b_forwarded;
    assign m_operand_b = operand_b_forwarded;

    // Output forwarded rs2 for store instructions
    assign rs2_forwarded_ex = operand_b_forwarded;

    // ========================================================================
    // ALU
    // ========================================================================

    logic [31:0] alu_out;
    logic [31:0] muldiv_out;
    logic [31:0] mul_out;
    logic [31:0] shift_amount;
    logic        alu_zero;
    logic        alu_less_than;
    logic        alu_less_than_unsigned;

    // For shift operations, use lower 5 bits only
    assign shift_amount = {27'b0, operand_b[4:0]};

    // Integer ALU operations (RV32I)
    always_comb begin
        case (id_ex_alu_op)
            ALU_ADD:  alu_out = operand_a + operand_b;
            ALU_SUB:  alu_out = operand_a - operand_b;
            ALU_AND:  alu_out = operand_a & operand_b;
            ALU_OR:   alu_out = operand_a | operand_b;
            ALU_XOR:  alu_out = operand_a ^ operand_b;
            ALU_SLL:  alu_out = operand_a << shift_amount;
            ALU_SRL:  alu_out = operand_a >> shift_amount;
            ALU_SRA:  alu_out = $signed(operand_a) >>> shift_amount;
            ALU_SLT:  alu_out = {31'b0, $signed(operand_a) < $signed(operand_b)};
            ALU_SLTU: alu_out = {31'b0, operand_a < operand_b};

            // Branch comparison operations (result used for branch_taken)
            ALU_EQ:   alu_out = {31'b0, operand_a == operand_b};
            ALU_NE:   alu_out = {31'b0, operand_a != operand_b};
            ALU_LT:   alu_out = {31'b0, $signed(operand_a) < $signed(operand_b)};
            ALU_GE:   alu_out = {31'b0, $signed(operand_a) >= $signed(operand_b)};
            ALU_LTU:  alu_out = {31'b0, operand_a < operand_b};
            ALU_GEU:  alu_out = {31'b0, operand_a >= operand_b};

            default:  alu_out = 32'h0;
        endcase

        
        // Debug: Show ALU computation for ADD operations (used by SW)
        // if (id_ex_alu_op == ALU_ADD && id_ex_alu_src) begin
        //     $display("[EX] ALU ADD: operand_a=0x%08x + operand_b(imm)=0x%08x = alu_out=0x%08x",
        //              operand_a, operand_b, alu_out);
        // end
    end

    // RV32M multiply unit
    logic signed [63:0] mul_ss;
    logic signed [63:0] mul_su;
    logic [63:0] mul_uu;
    logic        div_is_op;
    logic        div_start;
    logic        div_busy;
    logic        div_done;
    logic        div_signed;
    logic [31:0] div_quot;
    logic [31:0] div_rem;

    always_comb begin
        mul_ss = $signed({{32{operand_a[31]}}, operand_a}) *
                 $signed({{32{m_operand_b[31]}}, m_operand_b});
        mul_su = $signed({{32{operand_a[31]}}, operand_a}) *
                 $signed({32'b0, m_operand_b});
        mul_uu = {32'b0, operand_a} * {32'b0, m_operand_b};

        case (id_ex_m_op)
            FUNCT3_MUL:    mul_out = mul_ss[31:0];
            FUNCT3_MULH:   mul_out = mul_ss[63:32];
            FUNCT3_MULHSU: mul_out = mul_su[63:32];
            FUNCT3_MULHU:  mul_out = mul_uu[63:32];
            default:       mul_out = 32'h0;
        endcase

        case (id_ex_m_op)
            FUNCT3_DIV,
            FUNCT3_DIVU:   muldiv_out = div_quot;
            FUNCT3_REM,
            FUNCT3_REMU:   muldiv_out = div_rem;
            default:       muldiv_out = mul_out;
        endcase
    end

    assign div_is_op    = id_ex_m_ext && id_ex_m_op[2];
    assign div_signed   = ~id_ex_m_op[0];
    assign div_start    = id_ex_valid && div_is_op && !div_busy && !div_done;
    assign ex_busy      = div_busy || div_start;
    assign ex_result_valid = id_ex_valid && (!div_is_op || div_done);

    div_newton_raphson u_div_newton_raphson (
        .clk      (clk),
        .rst_n    (rst_n),
        .start    (div_start),
        .is_signed(div_signed),
        .dividend (operand_a),
        .divisor  (m_operand_b),
        .busy     (div_busy),
        .done     (div_done),
        .quotient (div_quot),
        .remainder(div_rem)
    );

    assign alu_result = id_ex_m_ext ? muldiv_out : alu_out;

    // ========================================================================
    // Branch/Jump logic
    // ========================================================================

    // Branch target = PC + immediate (offset)
    logic [31:0] actual_branch_target;

    // Branch taken if branch instruction and condition is true
    logic actual_branch_taken;
    logic pred_mismatch;
    logic [31:0] branch_fallthrough;

    assign actual_branch_taken = id_ex_branch && (alu_out[0] == 1'b1);
    assign actual_branch_target = id_ex_pc + id_ex_imm;
    assign branch_fallthrough  = id_ex_pc + 32'h4;

    // Jump target calculation
    // For JAL: target = PC + immediate
    // For JALR: target = (rs1 + immediate) & ~1 (clear LSB)
    logic [31:0] jalr_target;
    assign jalr_target = (operand_a + id_ex_imm) & 32'hFFFF_FFFE;

    // Determine if it's JALR by checking if alu_src is set for jump
    // (JAL doesn't need rs1, JALR does)
    assign jump_target = id_ex_alu_src ? jalr_target : (id_ex_pc + id_ex_imm);
    assign jump = id_ex_jump;

    // ========================================================================
    // BTB Update and Prediction Verification
    // ========================================================================

    // Only update BTB if this is a branch instruction and EX result is valid
    assign btb_ex_is_branch = id_ex_branch && id_ex_valid;
    assign btb_ex_pc        = id_ex_pc;
    assign btb_ex_taken     = actual_branch_taken;
    assign btb_ex_target    = actual_branch_target;
    assign btb_ex_valid     = id_ex_valid;

    // Prediction mismatch: if we predicted and actual result differs
    // Only relevant for branch instructions
    assign pred_mismatch = id_ex_branch && id_ex_valid &&
                           (if_pred_taken != actual_branch_taken ||
                            (if_pred_taken && if_pred_target != actual_branch_target));
    assign btb_pred_mismatch = pred_mismatch;

    // Redirect only on mispredict. For taken->not-taken recovery, redirect to PC+4.
    assign branch_taken  = pred_mismatch;
    assign branch_target = actual_branch_taken ? actual_branch_target
                                               : branch_fallthrough;

endmodule
