// ============================================================================
// Instruction Decode (ID) Stage
// ============================================================================
// Description: Decodes instructions and generates control signals
//              Extracts register addresses and immediate values
// ============================================================================

import riscv32i_pkg::*;

module id_stage (
    input  logic [31:0] inst,
    input  logic [31:0] pc,

    // Register file addresses
    output logic [4:0]  rs1_addr,
    output logic [4:0]  rs2_addr,
    output logic [4:0]  rd_addr,

    // Register file data for early jump calculation
    input  logic [31:0] rs1_data,

    // Immediate value
    output logic [31:0] imm,

    // Control signals
    output logic [3:0]  alu_op,
    output logic        m_ext,          // RV32M instruction
    output logic [2:0]  m_op,           // RV32M funct3
    output logic        alu_src,        // 0: rs2, 1: imm
    output logic        mem_read,
    output logic        mem_write,
    output logic [2:0]  mem_size,
    output logic        mem_unsigned,
    output logic        reg_write,
    output logic [1:0]  reg_src,        // 0: ALU, 1: MEM, 2: PC+4
    output logic        branch,
    output logic        jump,
    output logic        ecall,
    output logic        ebreak,

    // Early jump signals (ID stage)
    output logic        jump_id,
    output logic [31:0] jump_target_id,
    output logic        jalr_id,         // JALR indicator for hazard detection

    // Exception
    output logic        illegal_inst,

    // Valid signal
    input  logic        id_valid
);

    // ========================================================================
    // Instruction fields
    // ========================================================================

    logic [6:0]  opcode;
    logic [2:0]  funct3;
    logic [6:0]  funct7;

    assign opcode = inst[6:0];
    assign funct3 = inst[14:12];
    assign funct7 = inst[31:25];

    // For LUI, force rs1 to x0 (always 0) since LUI doesn't use rs1
    assign rs1_addr = (opcode == OP_LUI) ? 5'b00000 : inst[19:15];
    assign rs2_addr = inst[24:20];
    assign rd_addr = inst[11:7];

    // ========================================================================
    // Immediate generation
    // ========================================================================

    logic [31:0] imm_i;  // I-type
    logic [31:0] imm_s;  // S-type
    logic [31:0] imm_b;  // B-type
    logic [31:0] imm_u;  // U-type
    logic [31:0] imm_j;  // J-type

    assign imm_i = {{20{inst[31]}}, inst[31:20]};
    assign imm_s = {{20{inst[31]}}, inst[31:25], inst[11:7]};
    assign imm_b = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
    assign imm_u = {inst[31:12], 12'b0};
    assign imm_j = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};

    // ========================================================================
    // Control signal generation
    // ========================================================================

    always_comb begin
        // Default values
        alu_op = ALU_ADD;
        m_ext = 1'b0;
        m_op = 3'b000;
        alu_src = 1'b0;
        mem_read = 1'b0;
        mem_write = 1'b0;
        mem_size = MEM_WORD;
        mem_unsigned = 1'b0;
        reg_write = 1'b0;
        reg_src = REG_SRC_ALU;
        branch = 1'b0;
        jump = 1'b0;
        ecall = 1'b0;
        ebreak = 1'b0;
        illegal_inst = 1'b0;
        imm = 32'h0;

        if (id_valid) begin
            case (opcode)
                // ============================================================
                // LUI - Load Upper Immediate
                // ============================================================
                OP_LUI: begin
                    imm = imm_u;
                    alu_op = ALU_ADD;
                    alu_src = 1'b1;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_ALU;
                end

                // ============================================================
                // AUIPC - Add Upper Immediate to PC
                // ============================================================
                OP_AUIPC: begin
                    imm = imm_u;
                    alu_op = ALU_ADD;
                    alu_src = 1'b1;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_ALU;
                end

                // ============================================================
                // JAL - Jump and Link
                // ============================================================
                OP_JAL: begin
                    imm = imm_j;
                    jump = 1'b1;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_PC_4;
                end

                // ============================================================
                // JALR - Jump and Link Register
                // ============================================================
                OP_JALR: begin
                    imm = imm_i;
                    alu_op = ALU_ADD;
                    alu_src = 1'b1;      // Use immediate for address calculation
                    jump = 1'b1;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_PC_4;
                end

                // ============================================================
                // Branch instructions
                // ============================================================
                OP_BRANCH: begin
                    imm = imm_b;
                    branch = 1'b1;
                    case (funct3)
                        FUNCT3_BEQ:  alu_op = ALU_EQ;
                        FUNCT3_BNE:  alu_op = ALU_NE;
                        FUNCT3_BLT:  alu_op = ALU_LT;
                        FUNCT3_BGE:  alu_op = ALU_GE;
                        FUNCT3_BLTU: alu_op = ALU_LTU;
                        FUNCT3_BGEU: alu_op = ALU_GEU;
                        default:     illegal_inst = 1'b1;
                    endcase
                end

                // ============================================================
                // Load instructions
                // ============================================================
                OP_LOAD: begin
                    imm = imm_i;
                    alu_op = ALU_ADD;
                    alu_src = 1'b1;
                    mem_read = 1'b1;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_MEM;
                    case (funct3)
                        FUNCT3_LB:  begin mem_size = MEM_BYTE; mem_unsigned = 1'b0; end
                        FUNCT3_LH:  begin mem_size = MEM_HALF; mem_unsigned = 1'b0; end
                        FUNCT3_LW:  begin mem_size = MEM_WORD; mem_unsigned = 1'b0; end
                        FUNCT3_LBU: begin mem_size = MEM_BYTE; mem_unsigned = 1'b1; end
                        FUNCT3_LHU: begin mem_size = MEM_HALF; mem_unsigned = 1'b1; end
                        default:    illegal_inst = 1'b1;
                    endcase
                end

                // ============================================================
                // Store instructions
                // ============================================================
                OP_STORE: begin
                    imm = imm_s;
                    alu_op = ALU_ADD;
                    alu_src = 1'b1;
                    mem_write = 1'b1;
                    case (funct3)
                        FUNCT3_SB: mem_size = MEM_BYTE;
                        FUNCT3_SH: mem_size = MEM_HALF;
                        FUNCT3_SW: mem_size = MEM_WORD;
                        default:   illegal_inst = 1'b1;
                    endcase
                end

                // ============================================================
                // Immediate ALU operations
                // ============================================================
                OP_IMM: begin
                    imm = imm_i;
                    alu_src = 1'b1;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_ALU;
                    case (funct3)
                        FUNCT3_ADD_SUB: alu_op = ALU_ADD;
                        FUNCT3_SLT:     alu_op = ALU_SLT;
                        FUNCT3_SLTU:    alu_op = ALU_SLTU;
                        FUNCT3_XOR:     alu_op = ALU_XOR;
                        FUNCT3_OR:      alu_op = ALU_OR;
                        FUNCT3_AND:     alu_op = ALU_AND;
                        FUNCT3_SLL:     alu_op = ALU_SLL;
                        FUNCT3_SRL_SRA: begin
                            if (funct7 == FUNCT7_NORMAL)
                                alu_op = ALU_SRL;
                            else if (funct7 == FUNCT7_ALT)
                                alu_op = ALU_SRA;
                            else
                                illegal_inst = 1'b1;
                        end
                        default: illegal_inst = 1'b1;
                    endcase
                end

                // ============================================================
                // Register-Register ALU operations
                // ============================================================
                OP_REG: begin
                    alu_src = 1'b0;
                    reg_write = 1'b1;
                    reg_src = REG_SRC_ALU;
                    if (funct7 == FUNCT7_MULDIV) begin
                        m_ext = 1'b1;
                        case (funct3)
                            FUNCT3_MUL,
                            FUNCT3_MULH,
                            FUNCT3_MULHSU,
                            FUNCT3_MULHU,
                            FUNCT3_DIV,
                            FUNCT3_DIVU,
                            FUNCT3_REM,
                            FUNCT3_REMU: m_op = funct3;
                            default: illegal_inst = 1'b1;
                        endcase
                    end else begin
                        case (funct3)
                            FUNCT3_ADD_SUB: begin
                                if (funct7 == FUNCT7_NORMAL)
                                    alu_op = ALU_ADD;
                                else if (funct7 == FUNCT7_ALT)
                                    alu_op = ALU_SUB;
                                else
                                    illegal_inst = 1'b1;
                            end
                            FUNCT3_SLT:  alu_op = ALU_SLT;
                            FUNCT3_SLTU: alu_op = ALU_SLTU;
                            FUNCT3_XOR:  alu_op = ALU_XOR;
                            FUNCT3_OR:   alu_op = ALU_OR;
                            FUNCT3_AND:  alu_op = ALU_AND;
                            FUNCT3_SLL:  alu_op = ALU_SLL;
                            FUNCT3_SRL_SRA: begin
                                if (funct7 == FUNCT7_NORMAL)
                                    alu_op = ALU_SRL;
                                else if (funct7 == FUNCT7_ALT)
                                    alu_op = ALU_SRA;
                                else
                                    illegal_inst = 1'b1;
                            end
                            default: illegal_inst = 1'b1;
                        endcase
                    end
                end

                // ============================================================
                // FENCE - Memory ordering (NOP in this implementation)
                // ============================================================
                OP_FENCE: begin
                    // Treat as NOP
                end

                // ============================================================
                // SYSTEM - ECALL and EBREAK
                // ============================================================
                OP_SYSTEM: begin
                    case (inst[31:20])
                        IMM_ECALL:  ecall = 1'b1;
                        IMM_EBREAK: ebreak = 1'b1;
                        default:    illegal_inst = 1'b1;
                    endcase
                end

                // ============================================================
                // Illegal instruction
                // ============================================================
                default: begin
                    illegal_inst = 1'b1;
                end
            endcase
        end
    end

    // ========================================================================
    // Early jump calculation (ID stage)
    // ========================================================================
    // Calculate jump target in ID stage for JAL and JALR to reduce pipeline flush penalty

    always_comb begin
        jump_id = 1'b0;
        jump_target_id = 32'h0;
        jalr_id = 1'b0;

        if (id_valid) begin
            case (opcode)
                OP_JAL: begin
                    // JAL: target = PC + imm_j
                    jump_id = 1'b1;
                    jump_target_id = pc + imm_j;
                    jalr_id = 1'b0;

                    // Debug: Print JAL execution
                    // $display("[ID] JAL: PC=0x%08x, rd=x%0d, imm=0x%08x, target=0x%08x, id_valid=%b",
                    //          pc, rd_addr, imm_j, jump_target_id, id_valid);
                end

                OP_JALR: begin
                    // JALR: target = (rs1 + imm_i) & ~1
                    jump_id = 1'b1;
                    jump_target_id = (rs1_data + imm_i) & 32'hFFFF_FFFE;
                    jalr_id = 1'b1;  // Indicate this is JALR for hazard detection

                    // Debug: Print JALR execution
                    // $display("[ID] JALR: PC=0x%08x, rs1=%0d, rs1_data=0x%08x, imm=0x%08x, target=0x%08x",
                    //          pc, rs1_addr, rs1_data, imm_i, jump_target_id);
                end

                default: begin
                    jump_id = 1'b0;
                    jump_target_id = 32'h0;
                    jalr_id = 1'b0;
                end
            endcase
        end
    end

endmodule
