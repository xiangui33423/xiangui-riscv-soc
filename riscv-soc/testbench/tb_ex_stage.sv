// ============================================================================
// EX Stage Testbench
// ============================================================================

import riscv32i_pkg::*;

module tb_ex_stage;

    logic        clk;
    logic        rst_n;
    logic [31:0] id_ex_pc;
    logic [31:0] id_ex_rs1_data;
    logic [31:0] id_ex_rs2_data;
    logic [31:0] id_ex_imm;
    logic [3:0]  id_ex_alu_op;
    logic        id_ex_m_ext;
    logic [2:0]  id_ex_m_op;
    logic        id_ex_alu_src;
    logic        id_ex_branch;
    logic        id_ex_jump;
    logic        id_ex_valid;
    logic        if_pred_taken;
    logic [31:0] if_pred_target;
    logic [1:0]  forward_a;
    logic [1:0]  forward_b;
    logic [31:0] ex_mem_alu_result;
    logic [31:0] wb_data;
    logic [31:0] alu_result;
    logic [31:0] rs2_forwarded_ex;
    logic [31:0] branch_target;
    logic        branch_taken;
    logic [31:0] jump_target;
    logic        jump;
    logic [31:0] btb_ex_pc;
    logic        btb_ex_is_branch;
    logic        btb_ex_taken;
    logic [31:0] btb_ex_target;
    logic        btb_ex_valid;
    logic        btb_pred_mismatch;
    logic        ex_busy;
    logic        ex_result_valid;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    ex_stage #(
        .ENABLE_FORWARDING(1)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .id_ex_pc(id_ex_pc),
        .id_ex_rs1_data(id_ex_rs1_data),
        .id_ex_rs2_data(id_ex_rs2_data),
        .id_ex_imm(id_ex_imm),
        .id_ex_alu_op(id_ex_alu_op),
        .id_ex_m_ext(id_ex_m_ext),
        .id_ex_m_op(id_ex_m_op),
        .id_ex_alu_src(id_ex_alu_src),
        .id_ex_branch(id_ex_branch),
        .id_ex_jump(id_ex_jump),
        .id_ex_valid(id_ex_valid),
        .if_pred_taken(if_pred_taken),
        .if_pred_target(if_pred_target),
        .forward_a(forward_a),
        .forward_b(forward_b),
        .ex_mem_alu_result(ex_mem_alu_result),
        .wb_data(wb_data),
        .alu_result(alu_result),
        .rs2_forwarded_ex(rs2_forwarded_ex),
        .branch_target(branch_target),
        .branch_taken(branch_taken),
        .jump_target(jump_target),
        .jump(jump),
        .ex_busy(ex_busy),
        .ex_result_valid(ex_result_valid),
        .btb_ex_pc(btb_ex_pc),
        .btb_ex_is_branch(btb_ex_is_branch),
        .btb_ex_taken(btb_ex_taken),
        .btb_ex_target(btb_ex_target),
        .btb_ex_valid(btb_ex_valid),
        .btb_pred_mismatch(btb_pred_mismatch)
    );

    // Clock generation
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Test sequence
    initial begin
        $display("=== EX Stage Test Start ===");

        // Initialize
        id_ex_pc = 32'h0000_1000;
        id_ex_rs1_data = 32'h0;
        id_ex_rs2_data = 32'h0;
        id_ex_imm = 32'h0;
        id_ex_alu_op = ALU_ADD;
        id_ex_m_ext = 1'b0;
        id_ex_m_op = FUNCT3_MUL;
        id_ex_alu_src = 1'b0;
        id_ex_branch = 1'b0;
        id_ex_jump = 1'b0;
        id_ex_valid = 1'b1;
        rst_n = 1'b0;
        if_pred_taken = 1'b0;
        if_pred_target = 32'h0;
        forward_a = 2'b00;
        forward_b = 2'b00;
        ex_mem_alu_result = 32'h0;
        wb_data = 32'h0;

        #12;
        rst_n = 1'b1;
        #10;

        // Test 1: ADD
        $display("\n--- Test 1: ADD (10 + 20) ---");
        id_ex_rs1_data = 32'd10;
        id_ex_rs2_data = 32'd20;
        id_ex_alu_op = ALU_ADD;
        id_ex_alu_src = 1'b0;
        #1;
        if (alu_result == 32'd30) begin
            $display("PASS: 10 + 20 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 30, got %d", alu_result);
            fail_count++;
        end

        // Test 2: SUB
        $display("\n--- Test 2: SUB (100 - 30) ---");
        id_ex_rs1_data = 32'd100;
        id_ex_rs2_data = 32'd30;
        id_ex_alu_op = ALU_SUB;
        #1;
        if (alu_result == 32'd70) begin
            $display("PASS: 100 - 30 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 70, got %d", alu_result);
            fail_count++;
        end

        // Test 2.1: MUL
        $display("\n--- Test 2.1: MUL (7 * -3) ---");
        id_ex_rs1_data = 32'd7;
        id_ex_rs2_data = 32'hFFFF_FFFD;  // -3
        id_ex_m_ext = 1'b1;
        id_ex_m_op = FUNCT3_MUL;
        #1;
        if (alu_result == 32'hFFFF_FFEB) begin
            $display("PASS: MUL result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFFFF_FFEB, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 2.2: DIV
        $display("\n--- Test 2.2: DIV (-21 / -3) ---");
        id_ex_rs1_data = 32'hFFFF_FFEB;  // -21
        id_ex_rs2_data = 32'hFFFF_FFFD;  // -3
        id_ex_m_ext = 1'b1;
        id_ex_m_op = FUNCT3_DIV;
        #1;
        wait (ex_result_valid == 1'b0);
        wait (ex_result_valid);
        #1;
        if (alu_result == 32'd7) begin
            $display("PASS: DIV result = %0d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 7, got %0d", alu_result);
            fail_count++;
        end

        id_ex_m_ext = 1'b0;

        // Test 3: AND
        $display("\n--- Test 3: AND (0xFF00 & 0x0FF0) ---");
        id_ex_rs1_data = 32'h0000_FF00;
        id_ex_rs2_data = 32'h0000_0FF0;
        id_ex_alu_op = ALU_AND;
        #1;
        if (alu_result == 32'h0000_0F00) begin
            $display("PASS: AND result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x0F00, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 4: OR
        $display("\n--- Test 4: OR (0xF000 | 0x0F00) ---");
        id_ex_rs1_data = 32'h0000_F000;
        id_ex_rs2_data = 32'h0000_0F00;
        id_ex_alu_op = ALU_OR;
        #1;
        if (alu_result == 32'h0000_FF00) begin
            $display("PASS: OR result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFF00, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 5: XOR
        $display("\n--- Test 5: XOR (0xFFFF ^ 0xF0F0) ---");
        id_ex_rs1_data = 32'h0000_FFFF;
        id_ex_rs2_data = 32'h0000_F0F0;
        id_ex_alu_op = ALU_XOR;
        #1;
        if (alu_result == 32'h0000_0F0F) begin
            $display("PASS: XOR result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x0F0F, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 6: SLL (Shift Left Logical)
        $display("\n--- Test 6: SLL (0x1 << 4) ---");
        id_ex_rs1_data = 32'h0000_0001;
        id_ex_rs2_data = 32'd4;
        id_ex_alu_op = ALU_SLL;
        #1;
        if (alu_result == 32'h0000_0010) begin
            $display("PASS: SLL result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x10, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 7: SRL (Shift Right Logical)
        $display("\n--- Test 7: SRL (0x80 >> 2) ---");
        id_ex_rs1_data = 32'h0000_0080;
        id_ex_rs2_data = 32'd2;
        id_ex_alu_op = ALU_SRL;
        #1;
        if (alu_result == 32'h0000_0020) begin
            $display("PASS: SRL result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x20, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 8: SRA (Shift Right Arithmetic)
        $display("\n--- Test 8: SRA (0xFFFF_FF00 >>> 4) ---");
        id_ex_rs1_data = 32'hFFFF_FF00;
        id_ex_rs2_data = 32'd4;
        id_ex_alu_op = ALU_SRA;
        #1;
        if (alu_result == 32'hFFFF_FFF0) begin
            $display("PASS: SRA result = 0x%h", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFFFFFFF0, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 9: SLT (Set Less Than - signed)
        $display("\n--- Test 9: SLT (-5 < 10) ---");
        id_ex_rs1_data = 32'hFFFF_FFFB;  // -5
        id_ex_rs2_data = 32'd10;
        id_ex_alu_op = ALU_SLT;
        #1;
        if (alu_result == 32'd1) begin
            $display("PASS: -5 < 10 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 1, got %d", alu_result);
            fail_count++;
        end

        // Test 10: SLTU (Set Less Than Unsigned)
        $display("\n--- Test 10: SLTU (0xFFFFFFFB < 10) ---");
        id_ex_rs1_data = 32'hFFFF_FFFB;
        id_ex_rs2_data = 32'd10;
        id_ex_alu_op = ALU_SLTU;
        #1;
        if (alu_result == 32'd0) begin
            $display("PASS: 0xFFFFFFFB < 10 (unsigned) = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0, got %d", alu_result);
            fail_count++;
        end

        // Test 11: ADDI (ADD with immediate)
        $display("\n--- Test 11: ADDI (rs1=50, imm=25) ---");
        id_ex_rs1_data = 32'd50;
        id_ex_imm = 32'd25;
        id_ex_alu_op = ALU_ADD;
        id_ex_alu_src = 1'b1;  // Use immediate
        #1;
        if (alu_result == 32'd75) begin
            $display("PASS: 50 + 25 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 75, got %d", alu_result);
            fail_count++;
        end

        // Test 12: BEQ - Branch Equal (taken)
        $display("\n--- Test 12: BEQ (100 == 100, taken) ---");
        id_ex_pc = 32'h0000_2000;
        id_ex_rs1_data = 32'd100;
        id_ex_rs2_data = 32'd100;
        id_ex_imm = 32'h10;  // Branch offset
        id_ex_alu_op = ALU_EQ;
        id_ex_alu_src = 1'b0;
        id_ex_branch = 1'b1;
        #1;
        if (branch_taken && branch_target == 32'h0000_2010) begin
            $display("PASS: Branch taken to 0x%h", branch_target);
            pass_count++;
        end else begin
            $display("FAIL: branch_taken=%b, target=0x%h", branch_taken, branch_target);
            fail_count++;
        end

        // Test 13: BNE - Branch Not Equal (not taken)
        $display("\n--- Test 13: BNE (50 != 50, not taken) ---");
        id_ex_rs1_data = 32'd50;
        id_ex_rs2_data = 32'd50;
        id_ex_alu_op = ALU_NE;
        #1;
        if (!branch_taken) begin
            $display("PASS: Branch not taken");
            pass_count++;
        end else begin
            $display("FAIL: Branch should not be taken");
            fail_count++;
        end

        // Test 14: BLT - Branch Less Than (taken)
        $display("\n--- Test 14: BLT (-10 < 5, taken) ---");
        id_ex_rs1_data = 32'hFFFF_FFF6;  // -10
        id_ex_rs2_data = 32'd5;
        id_ex_alu_op = ALU_LT;
        #1;
        if (branch_taken) begin
            $display("PASS: Branch taken");
            pass_count++;
        end else begin
            $display("FAIL: Branch should be taken");
            fail_count++;
        end

        // Test 15: JAL - Jump and Link
        $display("\n--- Test 15: JAL (PC + offset) ---");
        id_ex_pc = 32'h0000_3000;
        id_ex_imm = 32'h100;
        id_ex_branch = 1'b0;
        id_ex_jump = 1'b1;
        id_ex_alu_src = 1'b0;  // JAL doesn't use alu_src
        #1;
        if (jump && jump_target == 32'h0000_3100) begin
            $display("PASS: Jump to 0x%h", jump_target);
            pass_count++;
        end else begin
            $display("FAIL: jump=%b, target=0x%h", jump, jump_target);
            fail_count++;
        end

        // Test 16: JALR - Jump and Link Register
        $display("\n--- Test 16: JALR (rs1 + offset) ---");
        id_ex_rs1_data = 32'h0000_5000;
        id_ex_imm = 32'h8;
        id_ex_alu_src = 1'b1;  // JALR uses alu_src
        #1;
        if (jump && jump_target == 32'h0000_5008) begin
            $display("PASS: Jump to 0x%h", jump_target);
            pass_count++;
        end else begin
            $display("FAIL: target=0x%h (expected 0x5008)", jump_target);
            fail_count++;
        end

        // Test 17: JALR with LSB clear
        $display("\n--- Test 17: JALR LSB clearing (0x5003 -> 0x5002) ---");
        id_ex_rs1_data = 32'h0000_5000;
        id_ex_imm = 32'h3;
        #1;
        if (jump_target == 32'h0000_5002) begin
            $display("PASS: LSB cleared, target=0x%h", jump_target);
            pass_count++;
        end else begin
            $display("FAIL: target=0x%h (expected 0x5002)", jump_target);
            fail_count++;
        end

        // Test 18: Forwarding from EX/MEM
        $display("\n--- Test 18: Forward operand A from EX/MEM ---");
        id_ex_rs1_data = 32'd999;  // This should be bypassed
        id_ex_rs2_data = 32'd10;
        ex_mem_alu_result = 32'd42;
        forward_a = 2'b10;  // Forward from EX/MEM
        forward_b = 2'b00;  // No forward
        id_ex_alu_op = ALU_ADD;
        id_ex_alu_src = 1'b0;
        id_ex_jump = 1'b0;
        #1;
        if (alu_result == 32'd52) begin
            $display("PASS: Forwarded 42 + 10 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 52, got %d", alu_result);
            fail_count++;
        end

        // Test 19: Forwarding from MEM/WB
        $display("\n--- Test 19: Forward operand B from MEM/WB ---");
        id_ex_rs1_data = 32'd100;
        id_ex_rs2_data = 32'd999;  // This should be bypassed
        wb_data = 32'd25;
        forward_a = 2'b00;
        forward_b = 2'b01;  // Forward from MEM/WB
        #1;
        if (alu_result == 32'd125) begin
            $display("PASS: 100 + forwarded 25 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 125, got %d", alu_result);
            fail_count++;
        end

        // Test 20: Both operands forwarded
        $display("\n--- Test 20: Both operands forwarded ---");
        id_ex_rs1_data = 32'd999;
        id_ex_rs2_data = 32'd888;
        ex_mem_alu_result = 32'd50;
        wb_data = 32'd30;
        forward_a = 2'b10;  // Forward A from EX/MEM
        forward_b = 2'b01;  // Forward B from MEM/WB
        #1;
        if (alu_result == 32'd80) begin
            $display("PASS: Forwarded 50 + 30 = %d", alu_result);
            pass_count++;
        end else begin
            $display("FAIL: Expected 80, got %d", alu_result);
            fail_count++;
        end

        // Test 21: BNE - Branch Not Equal
        $display("\n--- Test 21: BNE (5 != 3, should branch) ---");
        id_ex_rs1_data = 32'd5;
        id_ex_rs2_data = 32'd3;
        id_ex_alu_op = ALU_NE;  // BNE uses ALU_NE
        id_ex_branch = 1'b1;
        id_ex_alu_src = 1'b0;  // Use rs2, not immediate
        forward_a = 2'b00;
        forward_b = 2'b00;
        #1;
        if (branch_taken) begin
            $display("PASS: BNE branch taken");
            pass_count++;
        end else begin
            $display("FAIL: BNE should take branch, alu_result=%d", alu_result);
            fail_count++;
        end

        // Test 22: BLT - Branch Less Than
        $display("\n--- Test 22: BLT (-10 < 5, should branch) ---");
        id_ex_rs1_data = 32'hFFFFFFF6;  // -10
        id_ex_rs2_data = 32'd5;
        id_ex_alu_op = ALU_LT;  // BLT uses ALU_LT
        id_ex_branch = 1'b1;
        #1;
        if (branch_taken) begin
            $display("PASS: BLT branch taken");
            pass_count++;
        end else begin
            $display("FAIL: BLT should take branch");
            fail_count++;
        end

        // Test 23: BGE - Branch Greater or Equal
        $display("\n--- Test 23: BGE (10 >= 5, should branch) ---");
        id_ex_rs1_data = 32'd10;
        id_ex_rs2_data = 32'd5;
        id_ex_alu_op = ALU_GE;  // BGE uses ALU_GE
        id_ex_branch = 1'b1;
        #1;
        if (branch_taken) begin
            $display("PASS: BGE branch taken");
            pass_count++;
        end else begin
            $display("FAIL: BGE should take branch");
            fail_count++;
        end

        // Test 24: BLTU - Branch Less Than Unsigned
        $display("\n--- Test 24: BLTU (5 < 0xFFFFFFFF unsigned, should branch) ---");
        id_ex_rs1_data = 32'd5;
        id_ex_rs2_data = 32'hFFFFFFFF;
        id_ex_alu_op = ALU_LTU;  // BLTU uses ALU_LTU
        id_ex_branch = 1'b1;
        #1;
        if (branch_taken) begin
            $display("PASS: BLTU branch taken");
            pass_count++;
        end else begin
            $display("FAIL: BLTU should take branch");
            fail_count++;
        end

        // Test 25: BGEU - Branch Greater or Equal Unsigned
        $display("\n--- Test 25: BGEU (0xFFFFFFFF >= 5 unsigned, should branch) ---");
        id_ex_rs1_data = 32'hFFFFFFFF;
        id_ex_rs2_data = 32'd5;
        id_ex_alu_op = ALU_GEU;  // BGEU uses ALU_GEU
        id_ex_branch = 1'b1;
        #1;
        if (branch_taken) begin
            $display("PASS: BGEU branch taken");
            pass_count++;
        end else begin
            $display("FAIL: BGEU should take branch");
            fail_count++;
        end

        // Test 26: Shift boundary - shift by 0
        $display("\n--- Test 26: SLL shift by 0 ---");
        id_ex_rs1_data = 32'h12345678;
        id_ex_rs2_data = 32'd0;
        id_ex_alu_op = ALU_SLL;
        id_ex_branch = 1'b0;
        id_ex_alu_src = 1'b0;
        #1;
        if (alu_result == 32'h12345678) begin
            $display("PASS: Shift by 0 preserves value");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x12345678, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 27: Shift boundary - shift by 31
        $display("\n--- Test 27: SRL shift by 31 ---");
        id_ex_rs1_data = 32'h80000000;
        id_ex_rs2_data = 32'd31;
        id_ex_alu_op = ALU_SRL;
        #1;
        if (alu_result == 32'd1) begin
            $display("PASS: SRL by 31 correct");
            pass_count++;
        end else begin
            $display("FAIL: Expected 1, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 28: SRA sign extension
        $display("\n--- Test 28: SRA sign extension (negative number) ---");
        id_ex_rs1_data = 32'h80000000;
        id_ex_rs2_data = 32'd1;
        id_ex_alu_op = ALU_SRA;
        #1;
        if (alu_result == 32'hC0000000) begin
            $display("PASS: SRA sign extended correctly");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xC0000000, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 29: ADD overflow
        $display("\n--- Test 29: ADD overflow (wraps around) ---");
        id_ex_rs1_data = 32'hFFFFFFFF;
        id_ex_rs2_data = 32'd1;
        id_ex_alu_op = ALU_ADD;
        #1;
        if (alu_result == 32'h0) begin
            $display("PASS: ADD overflow wraps to 0");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0, got 0x%h", alu_result);
            fail_count++;
        end

        // Test 30: SUB underflow
        $display("\n--- Test 30: SUB underflow (wraps around) ---");
        id_ex_rs1_data = 32'd0;
        id_ex_rs2_data = 32'd1;
        id_ex_alu_op = ALU_SUB;
        #1;
        if (alu_result == 32'hFFFFFFFF) begin
            $display("PASS: SUB underflow wraps to 0xFFFFFFFF");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFFFFFFFF, got 0x%h", alu_result);
            fail_count++;
        end

        $display("\n=== All EX Stage Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
