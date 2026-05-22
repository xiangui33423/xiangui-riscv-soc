// ============================================================================
// ID/EX Pipeline Register Testbench
// ============================================================================

import riscv32i_pkg::*;

module tb_id_ex_regs;

    logic        clk;
    logic        rst_n;
    logic        stall_id;
    logic        flush_id;
    logic        flush_ex;
    logic [31:0] if_id_pc;
    logic [31:0] if_id_pc_plus_4;
    logic [31:0] rs1_data;
    logic [31:0] rs2_data;
    logic [31:0] imm_id;
    logic [4:0]  rs1_addr;
    logic [4:0]  rs2_addr;
    logic [4:0]  rd_addr_id;
    logic [3:0]  alu_op_id;
    logic        m_ext_id;
    logic [2:0]  m_op_id;
    logic        alu_src_id;
    logic        mem_read_id;
    logic        mem_write_id;
    logic [2:0]  mem_size_id;
    logic        mem_unsigned_id;
    logic        reg_write_id;
    logic [1:0]  reg_src_id;
    logic        branch_id;
    logic        jump_id;
    logic        ecall_id;
    logic        ebreak_id;
    logic        if_id_valid;
    logic        if_id_pred_taken;
    logic [31:0] if_id_pred_target;
    logic [31:0] id_ex_pc;
    logic [31:0] id_ex_pc_plus_4;
    logic [31:0] id_ex_rs1_data;
    logic [31:0] id_ex_rs2_data;
    logic [31:0] id_ex_imm;
    logic [4:0]  id_ex_rs1_addr;
    logic [4:0]  id_ex_rs2_addr;
    logic [4:0]  id_ex_rd_addr;
    logic [3:0]  id_ex_alu_op;
    logic        id_ex_m_ext;
    logic [2:0]  id_ex_m_op;
    logic        id_ex_alu_src;
    logic        id_ex_mem_read;
    logic        id_ex_mem_write;
    logic [2:0]  id_ex_mem_size;
    logic        id_ex_mem_unsigned;
    logic        id_ex_reg_write;
    logic [1:0]  id_ex_reg_src;
    logic        id_ex_branch;
    logic        id_ex_jump;
    logic        id_ex_ecall;
    logic        id_ex_ebreak;
    logic        id_ex_valid;
    logic        id_ex_pred_taken;
    logic [31:0] id_ex_pred_target;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    id_ex_regs dut (
        .clk(clk),
        .rst_n(rst_n),
        .stall_id(stall_id),
        .flush_id(flush_id),
        .flush_ex(flush_ex),
        .if_id_pc(if_id_pc),
        .if_id_pc_plus_4(if_id_pc_plus_4),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data),
        .imm_id(imm_id),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr_id(rd_addr_id),
        .alu_op_id(alu_op_id),
        .m_ext_id(m_ext_id),
        .m_op_id(m_op_id),
        .alu_src_id(alu_src_id),
        .mem_read_id(mem_read_id),
        .mem_write_id(mem_write_id),
        .mem_size_id(mem_size_id),
        .mem_unsigned_id(mem_unsigned_id),
        .reg_write_id(reg_write_id),
        .reg_src_id(reg_src_id),
        .branch_id(branch_id),
        .jump_id(jump_id),
        .ecall_id(ecall_id),
        .ebreak_id(ebreak_id),
        .if_id_valid(if_id_valid),
        .if_id_pred_taken(if_id_pred_taken),
        .if_id_pred_target(if_id_pred_target),
        .id_ex_pc(id_ex_pc),
        .id_ex_pc_plus_4(id_ex_pc_plus_4),
        .id_ex_rs1_data(id_ex_rs1_data),
        .id_ex_rs2_data(id_ex_rs2_data),
        .id_ex_imm(id_ex_imm),
        .id_ex_rs1_addr(id_ex_rs1_addr),
        .id_ex_rs2_addr(id_ex_rs2_addr),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_alu_op(id_ex_alu_op),
        .id_ex_m_ext(id_ex_m_ext),
        .id_ex_m_op(id_ex_m_op),
        .id_ex_alu_src(id_ex_alu_src),
        .id_ex_mem_read(id_ex_mem_read),
        .id_ex_mem_write(id_ex_mem_write),
        .id_ex_mem_size(id_ex_mem_size),
        .id_ex_mem_unsigned(id_ex_mem_unsigned),
        .id_ex_reg_write(id_ex_reg_write),
        .id_ex_reg_src(id_ex_reg_src),
        .id_ex_branch(id_ex_branch),
        .id_ex_jump(id_ex_jump),
        .id_ex_ecall(id_ex_ecall),
        .id_ex_ebreak(id_ex_ebreak),
        .id_ex_valid(id_ex_valid),
        .id_ex_pred_taken(id_ex_pred_taken),
        .id_ex_pred_target(id_ex_pred_target)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Task to initialize all inputs to known values
    task init_inputs;
        stall_id = 0;
        flush_id = 0;
        flush_ex = 0;
        if_id_pc = 0;
        if_id_pc_plus_4 = 0;
        rs1_data = 0;
        rs2_data = 0;
        imm_id = 0;
        rs1_addr = 0;
        rs2_addr = 0;
        rd_addr_id = 0;
        alu_op_id = ALU_ADD;
        m_ext_id = 1'b0;
        m_op_id = FUNCT3_MUL;
        alu_src_id = 0;
        mem_read_id = 0;
        mem_write_id = 0;
        mem_size_id = 3'b010;  // Word
        mem_unsigned_id = 0;
        reg_write_id = 0;
        reg_src_id = 2'b00;
        branch_id = 0;
        jump_id = 0;
        ecall_id = 0;
        ebreak_id = 0;
        if_id_valid = 0;
        if_id_pred_taken = 1'b0;
        if_id_pred_target = 32'h0;
    endtask

    // Test sequence
    initial begin
        $display("=== ID/EX Pipeline Register Test Start ===");

        // Initialize
        init_inputs();
        rst_n = 0;
        #20;
        rst_n = 1;
        @(posedge clk);

        // Test 1: Basic data transfer (ADD instruction)
        $display("\n--- Test 1: Basic data transfer (ADD) ---");
        if_id_pc = 32'h1000;
        if_id_pc_plus_4 = 32'h1004;
        rs1_data = 32'd10;
        rs2_data = 32'd20;
        rs1_addr = 5'd1;
        rs2_addr = 5'd2;
        rd_addr_id = 5'd3;
        alu_op_id = ALU_ADD;
        alu_src_id = 1'b0;
        reg_write_id = 1'b1;
        if_id_valid = 1'b1;
        @(posedge clk);
        #1;
        if (id_ex_pc == 32'h1000 && id_ex_rs1_data == 32'd10 &&
            id_ex_rs2_data == 32'd20 && id_ex_rd_addr == 5'd3 &&
            id_ex_alu_op == ALU_ADD && id_ex_reg_write == 1'b1) begin
            $display("PASS: Data transferred correctly");
            pass_count++;
        end else begin
            $display("FAIL: Data mismatch");
            fail_count++;
        end

        // Test 2: Load instruction control signals
        $display("\n--- Test 2: Load instruction (LW) ---");
        rs1_data = 32'h2000;
        rs2_data = 32'h0;
        imm_id = 32'h10;
        rs1_addr = 5'd5;
        rd_addr_id = 5'd6;
        alu_op_id = ALU_ADD;
        alu_src_id = 1'b1;  // Use immediate
        mem_read_id = 1'b1;
        mem_write_id = 1'b0;
        mem_size_id = 3'b010;  // Word
        reg_write_id = 1'b1;
        reg_src_id = 2'b01;  // Data from memory
        @(posedge clk);
        #1;
        if (id_ex_alu_src == 1'b1 && id_ex_mem_read == 1'b1 &&
            id_ex_mem_write == 1'b0 && id_ex_imm == 32'h10 &&
            id_ex_reg_src == 2'b01) begin
            $display("PASS: Load control signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Load control signals mismatch");
            fail_count++;
        end

        // Test 3: Store instruction control signals
        $display("\n--- Test 3: Store instruction (SW) ---");
        rs1_data = 32'h3000;
        rs2_data = 32'hDEADBEEF;
        imm_id = 32'h20;
        rs1_addr = 5'd7;
        rs2_addr = 5'd8;
        rd_addr_id = 5'd0;
        alu_op_id = ALU_ADD;
        alu_src_id = 1'b1;
        mem_read_id = 1'b0;
        mem_write_id = 1'b1;
        mem_size_id = 3'b010;
        reg_write_id = 1'b0;  // No write for store
        @(posedge clk);
        #1;
        if (id_ex_mem_write == 1'b1 && id_ex_mem_read == 1'b0 &&
            id_ex_reg_write == 1'b0 && id_ex_rs2_data == 32'hDEADBEEF) begin
            $display("PASS: Store control signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Store control signals mismatch");
            fail_count++;
        end

        // Test 4: Branch instruction
        $display("\n--- Test 4: Branch instruction (BEQ) ---");
        if_id_pc = 32'h4000;
        rs1_data = 32'd100;
        rs2_data = 32'd100;
        imm_id = 32'h100;  // Branch offset
        rs1_addr = 5'd9;
        rs2_addr = 5'd10;
        alu_op_id = ALU_EQ;
        alu_src_id = 1'b0;
        mem_read_id = 1'b0;
        mem_write_id = 1'b0;
        branch_id = 1'b1;
        jump_id = 1'b0;
        reg_write_id = 1'b0;
        @(posedge clk);
        #1;
        if (id_ex_branch == 1'b1 && id_ex_alu_op == ALU_EQ &&
            id_ex_imm == 32'h100) begin
            $display("PASS: Branch control signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Branch control signals mismatch");
            fail_count++;
        end

        // Test 5: Jump instruction (JAL)
        $display("\n--- Test 5: Jump instruction (JAL) ---");
        if_id_pc = 32'h5000;
        if_id_pc_plus_4 = 32'h5004;
        imm_id = 32'h200;
        rd_addr_id = 5'd1;  // Return address register
        jump_id = 1'b1;
        branch_id = 1'b0;
        reg_write_id = 1'b1;
        reg_src_id = 2'b10;  // PC+4
        @(posedge clk);
        #1;
        if (id_ex_jump == 1'b1 && id_ex_reg_write == 1'b1 &&
            id_ex_reg_src == 2'b10) begin
            $display("PASS: Jump control signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Jump control signals mismatch");
            fail_count++;
        end

        // Test 6: Stall behavior
        $display("\n--- Test 6: Stall behavior ---");
        stall_id = 1'b1;
        if_id_pc = 32'h6000;
        rs1_data = 32'd999;
        rs2_data = 32'd888;
        rd_addr_id = 5'd11;
        @(posedge clk);
        #1;
        if (id_ex_pc == 32'h5000 && id_ex_rs1_data != 32'd999) begin
            $display("PASS: Data held during stall");
            pass_count++;
        end else begin
            $display("FAIL: Data changed during stall");
            fail_count++;
        end

        // Test 7: Release stall
        $display("\n--- Test 7: Release stall ---");
        stall_id = 1'b0;
        @(posedge clk);
        #1;
        if (id_ex_pc == 32'h6000 && id_ex_rs1_data == 32'd999) begin
            $display("PASS: Data updated after stall release");
            pass_count++;
        end else begin
            $display("FAIL: Data not updated correctly");
            fail_count++;
        end

        // Test 8: flush_id inserts NOP
        $display("\n--- Test 8: Flush ID stage (flush_id) ---");
        flush_id = 1'b1;
        if_id_pc = 32'h7000;
        rs1_data = 32'd777;
        mem_write_id = 1'b1;
        reg_write_id = 1'b1;
        @(posedge clk);
        #1;
        if (id_ex_mem_write == 1'b0 && id_ex_reg_write == 1'b0 && id_ex_valid == 1'b0) begin
            $display("PASS: flush_id inserted NOP");
            pass_count++;
        end else begin
            $display("FAIL: flush_id did not clear control signals");
            fail_count++;
        end

        // Test 9: flush_ex inserts NOP
        $display("\n--- Test 9: Flush EX stage (flush_ex) ---");
        flush_id = 1'b0;
        flush_ex = 1'b1;
        if_id_pc = 32'h8000;
        rs1_data = 32'd555;
        mem_write_id = 1'b1;
        reg_write_id = 1'b1;
        branch_id = 1'b1;
        if_id_valid = 1'b1;
        @(posedge clk);
        #1;
        if (id_ex_mem_write == 1'b0 && id_ex_reg_write == 1'b0 &&
            id_ex_branch == 1'b0 && id_ex_valid == 1'b0) begin
            $display("PASS: flush_ex inserted NOP");
            pass_count++;
        end else begin
            $display("FAIL: flush_ex did not clear control signals");
            fail_count++;
        end

        // Test 10: Reset clears pipeline
        $display("\n--- Test 10: Reset behavior ---");
        flush_ex = 1'b0;
        rst_n = 0;
        @(posedge clk);
        #1;
        if (id_ex_mem_write == 1'b0 && id_ex_reg_write == 1'b0 &&
            id_ex_branch == 1'b0 && id_ex_jump == 1'b0 && id_ex_valid == 1'b0) begin
            $display("PASS: Reset cleared pipeline register");
            pass_count++;
        end else begin
            $display("FAIL: Reset did not clear properly");
            fail_count++;
        end

        #50;

        $display("\n=== All ID/EX Pipeline Register Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
