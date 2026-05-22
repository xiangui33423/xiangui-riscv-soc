// ============================================================================
// RISC-V 32I Package
// ============================================================================
// Description: Package containing constants, types, and parameters
// ============================================================================

package riscv32i_pkg;

    // ========================================================================
    // Opcodes
    // ========================================================================
    typedef enum logic [6:0] {
        OP_LUI    = 7'b0110111,
        OP_AUIPC  = 7'b0010111,
        OP_JAL    = 7'b1101111,
        OP_JALR   = 7'b1100111,
        OP_BRANCH = 7'b1100011,
        OP_LOAD   = 7'b0000011,
        OP_STORE  = 7'b0100011,
        OP_IMM    = 7'b0010011,
        OP_REG    = 7'b0110011,
        OP_FENCE  = 7'b0001111,
        OP_SYSTEM = 7'b1110011
    } opcode_e;

    // ========================================================================
    // ALU operations
    // ========================================================================
    typedef enum logic [3:0] {
        ALU_ADD  = 4'b0000,  // Addition
        ALU_SUB  = 4'b0001,  // Subtraction
        ALU_AND  = 4'b0010,  // Bitwise AND
        ALU_OR   = 4'b0011,  // Bitwise OR
        ALU_XOR  = 4'b0100,  // Bitwise XOR
        ALU_SLL  = 4'b0101,  // Shift left logical
        ALU_SRL  = 4'b0110,  // Shift right logical
        ALU_SRA  = 4'b0111,  // Shift right arithmetic
        ALU_SLT  = 4'b1000,  // Set less than (signed)
        ALU_SLTU = 4'b1001,  // Set less than (unsigned)
        ALU_EQ   = 4'b1010,  // Equal (for BEQ)
        ALU_NE   = 4'b1011,  // Not equal (for BNE)
        ALU_LT   = 4'b1100,  // Less than (for BLT)
        ALU_GE   = 4'b1101,  // Greater or equal (for BGE)
        ALU_LTU  = 4'b1110,  // Less than unsigned (for BLTU)
        ALU_GEU  = 4'b1111   // Greater or equal unsigned (for BGEU)
    } alu_op_e;

    // ========================================================================
    // Memory access size
    // ========================================================================
    typedef enum logic [2:0] {
        MEM_BYTE = 3'b000,  // Byte (8-bit)
        MEM_HALF = 3'b001,  // Half-word (16-bit)
        MEM_WORD = 3'b010   // Word (32-bit)
    } mem_size_e;

    // ========================================================================
    // Register source selector
    // ========================================================================
    typedef enum logic [1:0] {
        REG_SRC_ALU    = 2'b00,  // ALU result
        REG_SRC_MEM    = 2'b01,  // Memory data
        REG_SRC_PC_4   = 2'b10   // PC + 4
    } reg_src_e;

    // ========================================================================
    // Forwarding selector
    // ========================================================================
    typedef enum logic [1:0] {
        FWD_NONE   = 2'b00,  // No forwarding
        FWD_MEM_WB = 2'b01,  // Forward from MEM/WB
        FWD_EX_MEM = 2'b10   // Forward from EX/MEM
    } forward_e;

    // ========================================================================
    // AXI response
    // ========================================================================
    typedef enum logic [1:0] {
        AXI_OKAY   = 2'b00,
        AXI_EXOKAY = 2'b01,
        AXI_SLVERR = 2'b10,
        AXI_DECERR = 2'b11
    } axi_resp_e;

    // ========================================================================
    // Funct3 for different instruction types
    // ========================================================================

    // Branch funct3
    typedef enum logic [2:0] {
        FUNCT3_BEQ  = 3'b000,
        FUNCT3_BNE  = 3'b001,
        FUNCT3_BLT  = 3'b100,
        FUNCT3_BGE  = 3'b101,
        FUNCT3_BLTU = 3'b110,
        FUNCT3_BGEU = 3'b111
    } branch_funct3_e;

    // Load funct3
    typedef enum logic [2:0] {
        FUNCT3_LB  = 3'b000,
        FUNCT3_LH  = 3'b001,
        FUNCT3_LW  = 3'b010,
        FUNCT3_LBU = 3'b100,
        FUNCT3_LHU = 3'b101
    } load_funct3_e;

    // Store funct3
    typedef enum logic [2:0] {
        FUNCT3_SB = 3'b000,
        FUNCT3_SH = 3'b001,
        FUNCT3_SW = 3'b010
    } store_funct3_e;

    // ALU funct3
    typedef enum logic [2:0] {
        FUNCT3_ADD_SUB = 3'b000,
        FUNCT3_SLL     = 3'b001,
        FUNCT3_SLT     = 3'b010,
        FUNCT3_SLTU    = 3'b011,
        FUNCT3_XOR     = 3'b100,
        FUNCT3_SRL_SRA = 3'b101,
        FUNCT3_OR      = 3'b110,
        FUNCT3_AND     = 3'b111
    } alu_funct3_e;

    // RV32M funct3
    typedef enum logic [2:0] {
        FUNCT3_MUL    = 3'b000,
        FUNCT3_MULH   = 3'b001,
        FUNCT3_MULHSU = 3'b010,
        FUNCT3_MULHU  = 3'b011,
        FUNCT3_DIV    = 3'b100,
        FUNCT3_DIVU   = 3'b101,
        FUNCT3_REM    = 3'b110,
        FUNCT3_REMU   = 3'b111
    } muldiv_funct3_e;

    // ========================================================================
    // Funct7
    // ========================================================================
    parameter logic [6:0] FUNCT7_NORMAL = 7'b0000000;
    parameter logic [6:0] FUNCT7_ALT    = 7'b0100000;
    parameter logic [6:0] FUNCT7_MULDIV = 7'b0000001;

    // ========================================================================
    // System instructions
    // ========================================================================
    parameter logic [11:0] IMM_ECALL  = 12'h000;
    parameter logic [11:0] IMM_EBREAK = 12'h001;

    // ========================================================================
    // NOP instruction
    // ========================================================================
    parameter logic [31:0] INST_NOP = 32'h0000_0013; // ADDI x0, x0, 0

endpackage
