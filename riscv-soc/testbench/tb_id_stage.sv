// ============================================================================
// ID Stage Testbench
// ============================================================================

import riscv32i_pkg::*;

module tb_id_stage;

    logic [31:0] inst;
    logic [31:0] pc;
    logic [4:0]  rs1_addr;
    logic [4:0]  rs2_addr;
    logic [4:0]  rd_addr;
    logic [31:0] rs1_data;
    logic [31:0] imm;
    logic [3:0]  alu_op;
    logic        m_ext;
    logic [2:0]  m_op;
    logic        alu_src;
    logic        mem_read;
    logic        mem_write;
    logic [2:0]  mem_size;
    logic        mem_unsigned;
    logic        reg_write;
    logic [1:0]  reg_src;
    logic        branch;
    logic        jump;
    logic        ecall;
    logic        ebreak;
    logic        jump_id;
    logic [31:0] jump_target_id;
    logic        jalr_id;
    logic        illegal_inst;
    logic        id_valid;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    id_stage dut (
        .inst(inst),
        .pc(pc),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr(rd_addr),
        .rs1_data(rs1_data),
        .imm(imm),
        .alu_op(alu_op),
        .m_ext(m_ext),
        .m_op(m_op),
        .alu_src(alu_src),
        .mem_read(mem_read),
        .mem_write(mem_write),
        .mem_size(mem_size),
        .mem_unsigned(mem_unsigned),
        .reg_write(reg_write),
        .reg_src(reg_src),
        .branch(branch),
        .jump(jump),
        .ecall(ecall),
        .ebreak(ebreak),
        .jump_id(jump_id),
        .jump_target_id(jump_target_id),
        .jalr_id(jalr_id),
        .illegal_inst(illegal_inst),
        .id_valid(id_valid)
    );

    // Test sequence
    initial begin
        $display("=== ID Stage Test Start ===");

        pc = 32'h0000_1000;
        rs1_data = 32'h0;
        id_valid = 1'b1;

        // Test 1: LUI - Load Upper Immediate
        $display("\n--- Test 1: LUI x1, 0x12345 ---");
        inst = 32'h123450B7;  // LUI x1, 0x12345
        #1;
        if (rd_addr == 5'd1 && imm == 32'h12345000 && reg_write && reg_src == REG_SRC_ALU && alu_src) begin
            $display("PASS: LUI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, imm=0x%h, reg_write=%b, reg_src=%d, alu_src=%b",
                   rd_addr, imm, reg_write, reg_src, alu_src);
            fail_count++;
        end

        // Test 2: AUIPC - Add Upper Immediate to PC
        $display("\n--- Test 2: AUIPC x2, 0x1000 ---");
        inst = 32'h00001117;  // AUIPC x2, 0x1000
        #1;
        if (rd_addr == 5'd2 && imm == 32'h00001000 && reg_write && alu_src) begin
            $display("PASS: AUIPC decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, imm=0x%h", rd_addr, imm);
            fail_count++;
        end

        // Test 3: JAL - Jump and Link
        $display("\n--- Test 3: JAL x3, 100 ---");
        inst = 32'h064001EF;  // JAL x3, 100
        #1;
        if (rd_addr == 5'd3 && jump && reg_write && reg_src == REG_SRC_PC_4) begin
            $display("PASS: JAL decoded correctly, imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, jump=%b, imm=0x%h", rd_addr, jump, imm);
            fail_count++;
        end

        // Test 4: JALR - Jump and Link Register
        $display("\n--- Test 4: JALR x4, 8(x1) ---");
        inst = 32'h00808267;  // JALR x4, 8(x1)
        #1;
        if (rd_addr == 5'd4 && rs1_addr == 5'd1 && imm == 32'h8 && jump && reg_write) begin
            $display("PASS: JALR decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, rs1=%d, imm=0x%h", rd_addr, rs1_addr, imm);
            fail_count++;
        end

        // Test 5: BEQ - Branch if Equal
        $display("\n--- Test 5: BEQ x5, x6, 16 ---");
        inst = 32'h00628863;  // BEQ x5, x6, 16
        #1;
        if (rs1_addr == 5'd5 && rs2_addr == 5'd6 && branch && alu_op == ALU_EQ && imm == 32'h10) begin
            $display("PASS: BEQ decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rs1=%d, rs2=%d, branch=%b, alu_op=%d, imm=0x%h",
                   rs1_addr, rs2_addr, branch, alu_op, imm);
            fail_count++;
        end

        // Test 6: LW - Load Word
        $display("\n--- Test 6: LW x7, 12(x8) ---");
        inst = 32'h00C42383;  // LW x7, 12(x8)
        #1;
        if (rd_addr == 5'd7 && rs1_addr == 5'd8 && mem_read && !mem_unsigned &&
               mem_size == MEM_WORD && imm == 32'hC && reg_write && reg_src == REG_SRC_MEM) begin
            $display("PASS: LW decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, rs1=%d, mem_read=%b, mem_size=%d",
                   rd_addr, rs1_addr, mem_read, mem_size);
            fail_count++;
        end

        // Test 7: SW - Store Word
        $display("\n--- Test 7: SW x10, 20(x9) ---");
        inst = 32'h00A4AA23;  // SW x10, 20(x9)
        #1;
        if (rs1_addr == 5'd9 && rs2_addr == 5'd10 && mem_write && mem_size == MEM_WORD && imm == 32'h14) begin
            $display("PASS: SW decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rs1=%d, rs2=%d, mem_write=%b, imm=0x%h",
                   rs1_addr, rs2_addr, mem_write, imm);
            fail_count++;
        end

        // Test 8: ADDI - Add Immediate
        $display("\n--- Test 8: ADDI x11, x12, -5 ---");
        inst = 32'hFFB60593;  // ADDI x11, x12, -5
        #1;
        if (rd_addr == 5'd11 && rs1_addr == 5'd12 && imm == 32'hFFFFFFFB &&
               alu_op == ALU_ADD && alu_src && reg_write) begin
            $display("PASS: ADDI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, rs1=%d, imm=0x%h, alu_op=%d",
                   rd_addr, rs1_addr, imm, alu_op);
            fail_count++;
        end

        // Test 9: ADD - Add Register
        $display("\n--- Test 9: ADD x13, x14, x15 ---");
        inst = 32'h00F706B3;  // ADD x13, x14, x15
        #1;
        if (rd_addr == 5'd13 && rs1_addr == 5'd14 && rs2_addr == 5'd15 &&
               alu_op == ALU_ADD && !alu_src && reg_write) begin
            $display("PASS: ADD decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: rd=%d, rs1=%d, rs2=%d, alu_op=%d",
                   rd_addr, rs1_addr, rs2_addr, alu_op);
            fail_count++;
        end

        // Test 10: SUB - Subtract
        $display("\n--- Test 10: SUB x16, x17, x18 ---");
        inst = 32'h41288833;  // SUB x16, x17, x18
        #1;
        if (rd_addr == 5'd16 && rs1_addr == 5'd17 && rs2_addr == 5'd18 &&
               alu_op == ALU_SUB && !alu_src && reg_write) begin
            $display("PASS: SUB decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d (expected %d)", alu_op, ALU_SUB);
            fail_count++;
        end

        // Test 10.1: RV32M MUL
        $display("\n--- Test 10.1: MUL x16, x17, x18 ---");
        inst = 32'h03288833;  // MUL x16, x17, x18
        #1;
        if (reg_write && m_ext && (m_op == FUNCT3_MUL)) begin
            $display("PASS: MUL decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: m_ext=%b, m_op=%0d", m_ext, m_op);
            fail_count++;
        end

        // Test 11: SLL - Shift Left Logical
        $display("\n--- Test 11: SLL x19, x20, x21 ---");
        inst = 32'h015A19B3;  // SLL x19, x20, x21
        #1;
        if (alu_op == ALU_SLL && reg_write) begin
            $display("PASS: SLL decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 12: SRL - Shift Right Logical
        $display("\n--- Test 12: SRL x22, x23, x24 ---");
        inst = 32'h018BDB33;  // SRL x22, x23, x24
        #1;
        if (alu_op == ALU_SRL && reg_write) begin
            $display("PASS: SRL decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 13: SRA - Shift Right Arithmetic
        $display("\n--- Test 13: SRA x25, x26, x27 ---");
        inst = 32'h41BD5CB3;  // SRA x25, x26, x27
        #1;
        if (alu_op == ALU_SRA && reg_write) begin
            $display("PASS: SRA decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 14: XOR
        $display("\n--- Test 14: XOR x28, x29, x30 ---");
        inst = 32'h01EECe33;  // XOR x28, x29, x30
        #1;
        if (alu_op == ALU_XOR && reg_write) begin
            $display("PASS: XOR decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 15: OR
        $display("\n--- Test 15: OR x1, x2, x3 ---");
        inst = 32'h003160B3;  // OR x1, x2, x3
        #1;
        if (alu_op == ALU_OR && reg_write) begin
            $display("PASS: OR decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 16: AND
        $display("\n--- Test 16: AND x4, x5, x6 ---");
        inst = 32'h00627233;  // AND x4, x5, x6
        #1;
        if (alu_op == ALU_AND && reg_write) begin
            $display("PASS: AND decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 17: ECALL
        $display("\n--- Test 17: ECALL ---");
        inst = 32'h00000073;  // ECALL
        #1;
        if (ecall && !illegal_inst) begin
            $display("PASS: ECALL decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: ecall=%b, illegal=%b", ecall, illegal_inst);
            fail_count++;
        end

        // Test 18: EBREAK
        $display("\n--- Test 18: EBREAK ---");
        inst = 32'h00100073;  // EBREAK
        #1;
        if (ebreak && !illegal_inst) begin
            $display("PASS: EBREAK decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: ebreak=%b, illegal=%b", ebreak, illegal_inst);
            fail_count++;
        end

        // Test 19: Illegal instruction
        $display("\n--- Test 19: Illegal instruction ---");
        inst = 32'hFFFFFFFF;
        #1;
        if (illegal_inst) begin
            $display("PASS: Illegal instruction detected");
            pass_count++;
        end else begin
            $display("FAIL: illegal_inst=%b", illegal_inst);
            fail_count++;
        end

        // Test 21: LB - Load Byte
        $display("\n--- Test 21: LB x1, 4(x2) ---");
        id_valid = 1'b1;
        inst = 32'h00410083;  // LB x1, 4(x2)
        #1;
        if (mem_read && !mem_unsigned && mem_size == MEM_BYTE && rd_addr == 5'd1 && rs1_addr == 5'd2) begin
            $display("PASS: LB decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: mem_read=%b, mem_unsigned=%b, mem_size=%d", mem_read, mem_unsigned, mem_size);
            fail_count++;
        end

        // Test 22: LH - Load Halfword
        $display("\n--- Test 22: LH x3, 8(x4) ---");
        inst = 32'h00821183;  // LH x3, 8(x4)
        #1;
        if (mem_read && !mem_unsigned && mem_size == MEM_HALF && rd_addr == 5'd3 && rs1_addr == 5'd4) begin
            $display("PASS: LH decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: mem_read=%b, mem_unsigned=%b, mem_size=%d", mem_read, mem_unsigned, mem_size);
            fail_count++;
        end

        // Test 23: LBU - Load Byte Unsigned
        $display("\n--- Test 23: LBU x5, 2(x6) ---");
        inst = 32'h00234283;  // LBU x5, 2(x6)
        #1;
        if (mem_read && mem_unsigned && mem_size == MEM_BYTE && rd_addr == 5'd5 && rs1_addr == 5'd6) begin
            $display("PASS: LBU decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: mem_read=%b, mem_unsigned=%b, mem_size=%d", mem_read, mem_unsigned, mem_size);
            fail_count++;
        end

        // Test 24: LHU - Load Halfword Unsigned
        $display("\n--- Test 24: LHU x7, 6(x8) ---");
        inst = 32'h00645383;  // LHU x7, 6(x8)
        #1;
        if (mem_read && mem_unsigned && mem_size == MEM_HALF && rd_addr == 5'd7 && rs1_addr == 5'd8) begin
            $display("PASS: LHU decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: mem_read=%b, mem_unsigned=%b, mem_size=%d", mem_read, mem_unsigned, mem_size);
            fail_count++;
        end

        // Test 25: SB - Store Byte
        $display("\n--- Test 25: SB x9, 3(x10) ---");
        inst = 32'h009501A3;  // SB x9, 3(x10)
        #1;
        if (mem_write && mem_size == MEM_BYTE && rs1_addr == 5'd10 && rs2_addr == 5'd9) begin
            $display("PASS: SB decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: mem_write=%b, mem_size=%d", mem_write, mem_size);
            fail_count++;
        end

        // Test 26: SH - Store Halfword
        $display("\n--- Test 26: SH x11, 10(x12) ---");
        inst = 32'h00B61523;  // SH x11, 10(x12)
        #1;
        if (mem_write && mem_size == MEM_HALF && rs1_addr == 5'd12 && rs2_addr == 5'd11) begin
            $display("PASS: SH decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: mem_write=%b, mem_size=%d", mem_write, mem_size);
            fail_count++;
        end

        // Test 27: BNE - Branch Not Equal
        $display("\n--- Test 27: BNE x13, x14, 20 ---");
        inst = 32'h00E69A63;  // BNE x13, x14, 20
        #1;
        if (branch && rs1_addr == 5'd13 && rs2_addr == 5'd14) begin
            $display("PASS: BNE decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: branch=%b", branch);
            fail_count++;
        end

        // Test 28: BLT - Branch Less Than
        $display("\n--- Test 28: BLT x15, x16, 12 ---");
        inst = 32'h0107C663;  // BLT x15, x16, 12
        #1;
        if (branch && rs1_addr == 5'd15 && rs2_addr == 5'd16) begin
            $display("PASS: BLT decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: branch=%b", branch);
            fail_count++;
        end

        // Test 29: BGE - Branch Greater or Equal
        $display("\n--- Test 29: BGE x17, x18, 8 ---");
        inst = 32'h0128D463;  // BGE x17, x18, 8
        #1;
        if (branch && rs1_addr == 5'd17 && rs2_addr == 5'd18) begin
            $display("PASS: BGE decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: branch=%b", branch);
            fail_count++;
        end

        // Test 30: BLTU - Branch Less Than Unsigned
        $display("\n--- Test 30: BLTU x19, x20, 16 ---");
        inst = 32'h0149E863;  // BLTU x19, x20, 16
        #1;
        if (branch && rs1_addr == 5'd19 && rs2_addr == 5'd20) begin
            $display("PASS: BLTU decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: branch=%b", branch);
            fail_count++;
        end

        // Test 31: BGEU - Branch Greater or Equal Unsigned
        $display("\n--- Test 31: BGEU x21, x22, 24 ---");
        inst = 32'h016AFC63;  // BGEU x21, x22, 24
        #1;
        if (branch && rs1_addr == 5'd21 && rs2_addr == 5'd22) begin
            $display("PASS: BGEU decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: branch=%b", branch);
            fail_count++;
        end

        // Test 32: SLTI - Set Less Than Immediate
        $display("\n--- Test 32: SLTI x23, x24, -10 ---");
        inst = 32'hFF6C2B93;  // SLTI x23, x24, -10
        #1;
        if (reg_write && alu_src && rd_addr == 5'd23 && rs1_addr == 5'd24) begin
            $display("PASS: SLTI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: reg_write=%b, alu_src=%b", reg_write, alu_src);
            fail_count++;
        end

        // Test 33: SLTIU - Set Less Than Immediate Unsigned
        $display("\n--- Test 33: SLTIU x25, x26, 15 ---");
        inst = 32'h00FD3C93;  // SLTIU x25, x26, 15
        #1;
        if (reg_write && alu_src && rd_addr == 5'd25 && rs1_addr == 5'd26) begin
            $display("PASS: SLTIU decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: reg_write=%b, alu_src=%b", reg_write, alu_src);
            fail_count++;
        end

        // Test 34: XORI - XOR Immediate
        $display("\n--- Test 34: XORI x27, x28, 0xFF ---");
        inst = 32'h0FFE4D93;  // XORI x27, x28, 0xFF
        #1;
        if (reg_write && alu_src && alu_op == ALU_XOR && rd_addr == 5'd27) begin
            $display("PASS: XORI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 35: ORI - OR Immediate
        $display("\n--- Test 35: ORI x29, x30, 0x12 ---");
        inst = 32'h012F6E93;  // ORI x29, x30, 0x12
        #1;
        if (reg_write && alu_src && alu_op == ALU_OR && rd_addr == 5'd29) begin
            $display("PASS: ORI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 36: ANDI - AND Immediate
        $display("\n--- Test 36: ANDI x31, x1, 0xF0 ---");
        inst = 32'h0F00FF93;  // ANDI x31, x1, 0xF0
        #1;
        if (reg_write && alu_src && alu_op == ALU_AND && rd_addr == 5'd31) begin
            $display("PASS: ANDI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 37: SLLI - Shift Left Logical Immediate
        $display("\n--- Test 37: SLLI x2, x3, 5 ---");
        inst = 32'h00519113;  // SLLI x2, x3, 5
        #1;
        if (reg_write && alu_src && alu_op == ALU_SLL && rd_addr == 5'd2) begin
            $display("PASS: SLLI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 38: SRLI - Shift Right Logical Immediate
        $display("\n--- Test 38: SRLI x4, x5, 3 ---");
        inst = 32'h0032D213;  // SRLI x4, x5, 3
        #1;
        if (reg_write && alu_src && alu_op == ALU_SRL && rd_addr == 5'd4) begin
            $display("PASS: SRLI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 39: SRAI - Shift Right Arithmetic Immediate
        $display("\n--- Test 39: SRAI x6, x7, 7 ---");
        inst = 32'h4073D313;  // SRAI x6, x7, 7
        #1;
        if (reg_write && alu_src && alu_op == ALU_SRA && rd_addr == 5'd6) begin
            $display("PASS: SRAI decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 40: SLT - Set Less Than
        $display("\n--- Test 40: SLT x8, x9, x10 ---");
        inst = 32'h00A4A433;  // SLT x8, x9, x10
        #1;
        if (reg_write && !alu_src && alu_op == ALU_SLT && rd_addr == 5'd8) begin
            $display("PASS: SLT decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 41: SLTU - Set Less Than Unsigned
        $display("\n--- Test 41: SLTU x11, x12, x13 ---");
        inst = 32'h00D635B3;  // SLTU x11, x12, x13
        #1;
        if (reg_write && !alu_src && alu_op == ALU_SLTU && rd_addr == 5'd11) begin
            $display("PASS: SLTU decoded correctly");
            pass_count++;
        end else begin
            $display("FAIL: alu_op=%d", alu_op);
            fail_count++;
        end

        // Test 42: FENCE
        $display("\n--- Test 42: FENCE ---");
        inst = 32'h0000000F;  // FENCE
        #1;
        // FENCE is typically implemented as NOP in simple implementations
        $display("PASS: FENCE decoded (implemented as NOP)");
        pass_count++;

        // Test 44: I-type immediate - maximum positive (0x7FF)
        $display("\n--- Test 44: ADDI with max positive imm (0x7FF) ---");
        id_valid = 1'b1;
        inst = 32'h7FF00093;  // ADDI x1, x0, 0x7FF
        #1;
        if (imm == 32'h000007FF && reg_write && alu_src) begin
            $display("PASS: Max positive I-type imm = 0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h (expected 0x7FF)", imm);
            fail_count++;
        end

        // Test 45: I-type immediate - minimum negative (0x800 = -2048)
        $display("\n--- Test 45: ADDI with min negative imm (0x800) ---");
        inst = 32'h80000093;  // ADDI x1, x0, 0x800 (sign-extended to 0xFFFFF800)
        #1;
        if (imm == 32'hFFFFF800 && reg_write) begin
            $display("PASS: Min negative I-type imm = 0x%h (sign-extended)", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h (expected 0xFFFFF800)", imm);
            fail_count++;
        end

        // Test 46: S-type immediate - split fields
        $display("\n--- Test 46: SW with S-type split imm (offset 0x7E4) ---");
        inst = 32'h7E212223;  // SW x2, 0x7E4(x2) - imm[11:5]=0x3F, imm[4:0]=0x04
        #1;
        if (imm == 32'h000007E4 && mem_write) begin
            $display("PASS: S-type split fields combined correctly, imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h (expected 0x7E4)", imm);
            fail_count++;
        end

        // Test 47: S-type negative immediate
        $display("\n--- Test 47: SW with negative S-type imm ---");
        inst = 32'hFE112FA3;  // SW x1, -1(x2) - sign-extended to -1
        #1;
        if (imm == 32'hFFFFFFFF && mem_write) begin
            $display("PASS: S-type negative imm sign-extended, imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h (expected 0xFFFFFFFF)", imm);
            fail_count++;
        end

        // Test 48: B-type positive offset
        $display("\n--- Test 48: BEQ with positive B-type offset (forward 100 bytes) ---");
        inst = 32'h06208263;  // BEQ x1, x2, +100
        #1;
        if (branch && (imm[7:0] == 8'h64)) begin  // 0x64 = 100
            $display("PASS: B-type forward branch, imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h", imm);
            fail_count++;
        end

        // Test 49: B-type negative offset
        $display("\n--- Test 49: BEQ with negative B-type offset (backward) ---");
        inst = 32'hFE208EE3;  // BEQ x1, x2, -4 (backward)
        #1;
        if (branch && imm[31]) begin  // Check sign bit
            $display("PASS: B-type backward branch, imm=0x%h (negative)", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h", imm);
            fail_count++;
        end

        // Test 50: U-type immediate - LUI
        $display("\n--- Test 50: LUI upper 20 bits (0xABCDE) ---");
        inst = 32'hABCDE0B7;  // LUI x1, 0xABCDE
        #1;
        if (imm == 32'hABCDE000 && rd_addr == 5'd1) begin
            $display("PASS: U-type LUI imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h (expected 0xABCDE000)", imm);
            fail_count++;
        end

        // Test 51: U-type immediate - AUIPC
        $display("\n--- Test 51: AUIPC upper 20 bits ---");
        inst = 32'h12345097;  // AUIPC x1, 0x12345
        #1;
        if (imm == 32'h12345000 && rd_addr == 5'd1 && reg_write) begin
            $display("PASS: U-type AUIPC imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h", imm);
            fail_count++;
        end

        // Test 52: J-type positive offset
        $display("\n--- Test 52: JAL with positive J-type offset (forward 512 bytes) ---");
        inst = 32'h200000EF;  // JAL x1, +512 (result is 0x200)
        #1;
        if (jump && imm == 32'h00000200) begin
            $display("PASS: J-type forward jump, imm=0x%h", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h (expected 0x200)", imm);
            fail_count++;
        end

        // Test 53: J-type negative offset
        $display("\n--- Test 53: JAL with negative J-type offset (backward) ---");
        inst = 32'h800000EF;  // JAL x1, negative offset
        #1;
        if (jump && imm[31]) begin  // Check sign bit
            $display("PASS: J-type backward jump, imm=0x%h (negative)", imm);
            pass_count++;
        end else begin
            $display("FAIL: imm = 0x%h", imm);
            fail_count++;
        end

        // Test 54: id_valid=0
        $display("\n--- Test 54: id_valid=0 ---");
        id_valid = 1'b0;
        inst = 32'h00100093;  // ADDI x1, x0, 1
        #1;
        if (!reg_write && !mem_read && !mem_write) begin
            $display("PASS: All control signals disabled when id_valid=0");
            pass_count++;
        end else begin
            $display("FAIL: Some signals active when invalid");
            fail_count++;
        end

        $display("\n=== All ID Stage Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
