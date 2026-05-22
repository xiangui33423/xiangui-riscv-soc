// ============================================================================
// RV64I/M Instruction Decoder
// ============================================================================

module decoder_rv64 (
    input  logic [31:0] inst,
    output logic [6:0]  opcode,
    output logic [4:0]  rd,
    output logic [4:0]  rs1,
    output logic [4:0]  rs2,
    output logic [2:0]  funct3,
    output logic [6:0]  funct7,
    output logic [63:0] imm,
    output logic [4:0]  alu_op,
    output logic        reg_write,
    output logic        mem_read,
    output logic        mem_write,
    output logic        branch,
    output logic        jump,
    output logic        jalr,
    output logic        is_32bit,
    output logic        use_rs2,  // 1 for R-type, 0 for I-type
    output logic        csr_op,
    output logic        csr_imm,
    output logic [1:0]  csr_cmd,
    output logic [11:0] csr_addr,
    output logic        ecall,
    output logic        ebreak,
    output logic        mret,
    output logic        sret,
    output logic        wfi,
    output logic        sfence_vma,
    output logic        atomic,
    output logic [4:0]  atomic_op,
    output logic        illegal
);

    localparam logic [1:0] CSR_CMD_NONE  = 2'b00;
    localparam logic [1:0] CSR_CMD_WRITE = 2'b01;
    localparam logic [1:0] CSR_CMD_SET   = 2'b10;
    localparam logic [1:0] CSR_CMD_CLEAR = 2'b11;

    localparam logic [4:0] ALU_ADD    = 5'h00;
    localparam logic [4:0] ALU_SLL    = 5'h01;
    localparam logic [4:0] ALU_SLT    = 5'h02;
    localparam logic [4:0] ALU_SLTU   = 5'h03;
    localparam logic [4:0] ALU_XOR    = 5'h04;
    localparam logic [4:0] ALU_SRL    = 5'h05;
    localparam logic [4:0] ALU_OR     = 5'h06;
    localparam logic [4:0] ALU_AND    = 5'h07;
    localparam logic [4:0] ALU_SUB    = 5'h08;
    localparam logic [4:0] ALU_SRA    = 5'h0D;
    localparam logic [4:0] ALU_AUIPC  = 5'h0E;
    localparam logic [4:0] ALU_LUI    = 5'h0F;
    localparam logic [4:0] ALU_MUL    = 5'h10;
    localparam logic [4:0] ALU_MULH   = 5'h11;
    localparam logic [4:0] ALU_MULHSU = 5'h12;
    localparam logic [4:0] ALU_MULHU  = 5'h13;
    localparam logic [4:0] ALU_DIV    = 5'h14;
    localparam logic [4:0] ALU_DIVU   = 5'h15;
    localparam logic [4:0] ALU_REM    = 5'h16;
    localparam logic [4:0] ALU_REMU   = 5'h17;
    localparam logic [4:0] ALU_MULW   = 5'h18;
    localparam logic [4:0] ALU_DIVW   = 5'h19;
    localparam logic [4:0] ALU_DIVUW  = 5'h1A;
    localparam logic [4:0] ALU_REMW   = 5'h1B;
    localparam logic [4:0] ALU_REMUW  = 5'h1C;

    assign opcode = inst[6:0];
    assign rd = inst[11:7];
    assign rs1 = inst[19:15];
    assign rs2 = inst[24:20];
    assign funct3 = inst[14:12];
    assign funct7 = inst[31:25];
    assign csr_addr = inst[31:20];

    // Immediate generation
    logic [63:0] imm_i, imm_s, imm_b, imm_u, imm_j;
    assign imm_i = {{52{inst[31]}}, inst[31:20]};
    assign imm_s = {{52{inst[31]}}, inst[31:25], inst[11:7]};
    assign imm_b = {{51{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
    assign imm_u = {{32{inst[31]}}, inst[31:12], 12'h0};
    assign imm_j = {{43{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};

    always_comb begin
        // Defaults
        imm = 64'h0;
        alu_op = ALU_ADD;
        reg_write = 1'b0;
        mem_read = 1'b0;
        mem_write = 1'b0;
        branch = 1'b0;
        jump = 1'b0;
        jalr = 1'b0;
        is_32bit = 1'b0;
        use_rs2 = 1'b0;
        csr_op = 1'b0;
        csr_imm = 1'b0;
        csr_cmd = CSR_CMD_NONE;
        ecall = 1'b0;
        ebreak = 1'b0;
        mret = 1'b0;
        sret = 1'b0;
        wfi = 1'b0;
        sfence_vma = 1'b0;
        atomic = 1'b0;
        atomic_op = 5'h0;
        illegal = 1'b0;

        case (opcode)
            7'b0110011: begin // R-type (ADD/SUB + RV64M)
                use_rs2 = 1'b1;
                if ((funct7 == 7'b0000000) || (funct7 == 7'b0100000)) begin
                    reg_write = 1'b1;
                    alu_op = {1'b0, funct7[5], funct3};
                end else if (funct7 == 7'b0000001) begin
                    reg_write = 1'b1;
                    case (funct3)
                        3'b000: alu_op = ALU_MUL;
                        3'b001: alu_op = ALU_MULH;
                        3'b010: alu_op = ALU_MULHSU;
                        3'b011: alu_op = ALU_MULHU;
                        3'b100: alu_op = ALU_DIV;
                        3'b101: alu_op = ALU_DIVU;
                        3'b110: alu_op = ALU_REM;
                        3'b111: alu_op = ALU_REMU;
                        default: illegal = 1'b1;
                    endcase
                end else begin
                    illegal = 1'b1;
                end
            end
            7'b0111011: begin // R-type 32-bit (ADDW/SUBW + RV64M W-form)
                use_rs2 = 1'b1;
                if ((funct7 == 7'b0000000) || (funct7 == 7'b0100000)) begin
                    reg_write = 1'b1;
                    is_32bit = 1'b1;
                    alu_op = {1'b0, funct7[5], funct3};
                end else if (funct7 == 7'b0000001) begin
                    reg_write = 1'b1;
                    is_32bit = 1'b1;
                    case (funct3)
                        3'b000: alu_op = ALU_MULW;
                        3'b100: alu_op = ALU_DIVW;
                        3'b101: alu_op = ALU_DIVUW;
                        3'b110: alu_op = ALU_REMW;
                        3'b111: alu_op = ALU_REMUW;
                        default: illegal = 1'b1;
                    endcase
                end else begin
                    illegal = 1'b1;
                end
            end
            7'b0010011: begin // I-type (ADDI, etc.)
                reg_write = 1'b1;
                imm = imm_i;
                alu_op = ((funct3 == 3'b101) || (funct3 == 3'b001)) ? {1'b0, funct7[5], funct3} : {2'b00, funct3};
            end
            7'b0011011: begin // I-type 32-bit (ADDIW/SLLIW/SRLIW/SRAIW)
                reg_write = 1'b1;
                is_32bit = 1'b1;
                imm = imm_i;
                alu_op = ((funct3 == 3'b101) || (funct3 == 3'b001)) ? {1'b0, funct7[5], funct3} : ALU_ADD;
            end
            7'b0000011: begin // Load (LD, LW, LH, LB)
                reg_write = 1'b1;
                mem_read = 1'b1;
                imm = imm_i;
                alu_op = ALU_ADD;
            end
            7'b0100011: begin // Store (SD, SW, SH, SB)
                mem_write = 1'b1;
                use_rs2 = 1'b1;
                imm = imm_s;
                alu_op = ALU_ADD;
            end
            7'b1100011: begin // Branch (BEQ, BNE, etc.)
                branch = 1'b1;
                imm = imm_b;
                use_rs2 = 1'b1;
                case (funct3)
                    3'b000: alu_op = ALU_ADD;  // BEQ
                    3'b001: alu_op = ALU_SLL;  // BNE
                    3'b100: alu_op = ALU_SLT;  // BLT
                    3'b101: alu_op = ALU_SRL;  // BGE
                    3'b110: alu_op = ALU_SLTU; // BLTU
                    3'b111: alu_op = ALU_AND;  // BGEU
                    default: alu_op = ALU_ADD;
                endcase
            end
            7'b1101111: begin // JAL
                reg_write = 1'b1;
                jump = 1'b1;
                imm = imm_j;
            end
            7'b1100111: begin // JALR
                reg_write = 1'b1;
                jump = 1'b1;
                jalr = 1'b1;
                imm = imm_i;
            end
            7'b0110111: begin // LUI
                reg_write = 1'b1;
                imm = imm_u;
                alu_op = ALU_LUI;
            end
            7'b0010111: begin // AUIPC
                reg_write = 1'b1;
                imm = imm_u;
                alu_op = ALU_AUIPC;
            end
            7'b0001111: begin // FENCE / FENCE.I
                // This core currently treats fence-family instructions as
                // architecturally legal ordering points without additional
                // microarchitectural action. That is sufficient for the
                // existing uncached MMIO / test workloads and avoids taking
                // an illegal-instruction trap on standard compiler-emitted
                // fences.
                illegal = 1'b0;
            end
            7'b0101111: begin // RV64A atomics
                if ((funct3 == 3'b010) || (funct3 == 3'b011)) begin
                    atomic = 1'b1;
                    atomic_op = inst[31:27];
                    reg_write = 1'b1;
                    use_rs2 = (inst[31:27] != 5'b00010); // LR has no rs2 dependency
                    case (inst[31:27])
                        5'b00010, // LR
                        5'b00011, // SC
                        5'b00001, // AMOSWAP
                        5'b00000, // AMOADD
                        5'b00100, // AMOXOR
                        5'b01100, // AMOAND
                        5'b01000, // AMOOR
                        5'b10000, // AMOMIN
                        5'b10100, // AMOMAX
                        5'b11000, // AMOMINU
                        5'b11100: begin // AMOMAXU
                            illegal = 1'b0;
                        end
                        default: illegal = 1'b1;
                    endcase
                end else begin
                    illegal = 1'b1;
                end
            end
            7'b1110011: begin // SYSTEM / CSR
                case (funct3)
                    3'b001: begin // CSRRW
                        csr_op = 1'b1;
                        csr_cmd = CSR_CMD_WRITE;
                        reg_write = (rd != 5'h0);
                    end
                    3'b010: begin // CSRRS
                        csr_op = 1'b1;
                        csr_cmd = CSR_CMD_SET;
                        reg_write = (rd != 5'h0);
                    end
                    3'b011: begin // CSRRC
                        csr_op = 1'b1;
                        csr_cmd = CSR_CMD_CLEAR;
                        reg_write = (rd != 5'h0);
                    end
                    3'b101: begin // CSRRWI
                        csr_op = 1'b1;
                        csr_imm = 1'b1;
                        csr_cmd = CSR_CMD_WRITE;
                        reg_write = (rd != 5'h0);
                    end
                    3'b110: begin // CSRRSI
                        csr_op = 1'b1;
                        csr_imm = 1'b1;
                        csr_cmd = CSR_CMD_SET;
                        reg_write = (rd != 5'h0);
                    end
                    3'b111: begin // CSRRCI
                        csr_op = 1'b1;
                        csr_imm = 1'b1;
                        csr_cmd = CSR_CMD_CLEAR;
                        reg_write = (rd != 5'h0);
                    end
                    3'b000: begin
                        if (inst == 32'h0000_0073)
                            ecall = 1'b1;
                        else if (inst == 32'h0010_0073)
                            ebreak = 1'b1;
                        else if (inst == 32'h3020_0073)
                            mret = 1'b1;
                        else if (inst == 32'h1020_0073)
                            sret = 1'b1;
                        else if (inst == 32'h1050_0073)
                            wfi = 1'b1;
                        else if (inst[31:25] == 7'b0001001)
                            sfence_vma = 1'b1;
                        else
                            illegal = 1'b1;
                    end
                    default: begin
                        illegal = 1'b1;
                    end
                endcase
            end
            default: begin
                illegal = 1'b1;
            end
        endcase
    end

endmodule
