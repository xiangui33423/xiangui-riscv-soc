// ============================================================================
// RISC-V 64I Package
// ============================================================================

package riscv64i_pkg;

    parameter XLEN = 64;
    parameter ILEN = 32;
    parameter ADDR_WIDTH = 64;

    typedef enum logic [6:0] {
        OP_LOAD   = 7'b0000011,
        OP_STORE  = 7'b0100011,
        OP_BRANCH = 7'b1100011,
        OP_JALR   = 7'b1100111,
        OP_JAL    = 7'b1101111,
        OP_OP_IMM = 7'b0010011,
        OP_OP     = 7'b0110011,
        OP_OP_IMM_32 = 7'b0011011,
        OP_OP_32  = 7'b0111011,
        OP_LUI    = 7'b0110111,
        OP_AUIPC  = 7'b0010111,
        OP_SYSTEM = 7'b1110011
    } opcode_e;

    typedef enum logic [2:0] {
        FUNCT3_ADD  = 3'b000,
        FUNCT3_SLL  = 3'b001,
        FUNCT3_SLT  = 3'b010,
        FUNCT3_SLTU = 3'b011,
        FUNCT3_XOR  = 3'b100,
        FUNCT3_SRL  = 3'b101,
        FUNCT3_OR   = 3'b110,
        FUNCT3_AND  = 3'b111
    } funct3_e;

endpackage
