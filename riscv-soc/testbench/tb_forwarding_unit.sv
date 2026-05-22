// ============================================================================
// Forwarding Unit Testbench
// ============================================================================

module tb_forwarding_unit;

    logic [4:0]  id_ex_rs1_addr;
    logic [4:0]  id_ex_rs2_addr;
    logic [4:0]  ex_mem_rd_addr;
    logic        ex_mem_reg_write;
    logic [4:0]  mem_wb_rd_addr;
    logic        mem_wb_reg_write;
    logic [1:0]  forward_a;
    logic [1:0]  forward_b;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    forwarding_unit dut (
        .id_ex_rs1_addr(id_ex_rs1_addr),
        .id_ex_rs2_addr(id_ex_rs2_addr),
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_reg_write(ex_mem_reg_write),
        .mem_wb_rd_addr(mem_wb_rd_addr),
        .mem_wb_reg_write(mem_wb_reg_write),
        .forward_a(forward_a),
        .forward_b(forward_b)
    );

    // Test sequence
    initial begin
        $display("=== Forwarding Unit Test Start ===");

        // Initialize
        id_ex_rs1_addr = 5'h0;
        id_ex_rs2_addr = 5'h0;
        ex_mem_rd_addr = 5'h0;
        ex_mem_reg_write = 1'b0;
        mem_wb_rd_addr = 5'h0;
        mem_wb_reg_write = 1'b0;
        #1;

        // Test 1: No forwarding
        $display("\n--- Test 1: No forwarding ---");
        id_ex_rs1_addr = 5'd1;
        id_ex_rs2_addr = 5'd2;
        ex_mem_rd_addr = 5'd3;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd4;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b00 && forward_b == 2'b00) begin
            $display("PASS: No forwarding");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 2: Forward A from EX/MEM
        $display("\n--- Test 2: Forward A from EX/MEM ---");
        ex_mem_rd_addr = 5'd1;  // Match rs1
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b00) begin
            $display("PASS: Forward A from EX/MEM");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 3: Forward B from EX/MEM
        $display("\n--- Test 3: Forward B from EX/MEM ---");
        ex_mem_rd_addr = 5'd2;  // Match rs2
        #1;
        if (forward_a == 2'b00 && forward_b == 2'b10) begin
            $display("PASS: Forward B from EX/MEM");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 4: Forward A from MEM/WB
        $display("\n--- Test 4: Forward A from MEM/WB ---");
        ex_mem_rd_addr = 5'd5;  // No match
        mem_wb_rd_addr = 5'd1;  // Match rs1
        #1;
        if (forward_a == 2'b01 && forward_b == 2'b00) begin
            $display("PASS: Forward A from MEM/WB");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 5: Forward B from MEM/WB
        $display("\n--- Test 5: Forward B from MEM/WB ---");
        mem_wb_rd_addr = 5'd2;  // Match rs2
        #1;
        if (forward_a == 2'b00 && forward_b == 2'b01) begin
            $display("PASS: Forward B from MEM/WB");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 6: Both operands forwarded
        $display("\n--- Test 6: Both from EX/MEM ---");
        id_ex_rs1_addr = 5'd10;
        id_ex_rs2_addr = 5'd11;
        ex_mem_rd_addr = 5'd10;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd11;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b01) begin
            $display("PASS: A from EX/MEM, B from MEM/WB");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 7: Priority test (EX/MEM has priority over MEM/WB)
        $display("\n--- Test 7: EX/MEM priority ---");
        id_ex_rs1_addr = 5'd5;
        ex_mem_rd_addr = 5'd5;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd5;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b10) begin
            $display("PASS: EX/MEM has priority");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b (expected 2'b10)", forward_a);
            fail_count++;
        end

        // Test 8: Don't forward x0
        $display("\n--- Test 8: Don't forward x0 ---");
        id_ex_rs1_addr = 5'd0;
        ex_mem_rd_addr = 5'd0;
        ex_mem_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b00) begin
            $display("PASS: x0 not forwarded");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b (expected 2'b00)", forward_a);
            fail_count++;
        end

        // Test 9: reg_write disabled
        $display("\n--- Test 9: reg_write disabled ---");
        id_ex_rs1_addr = 5'd3;
        ex_mem_rd_addr = 5'd3;
        ex_mem_reg_write = 1'b0;  // Disabled
        #1;
        if (forward_a == 2'b00) begin
            $display("PASS: No forward when reg_write=0");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b", forward_a);
            fail_count++;
        end

        // Test 10: Both operands from EX/MEM
        $display("\n--- Test 10: Both operands from EX/MEM ---");
        id_ex_rs1_addr = 5'd7;
        id_ex_rs2_addr = 5'd7;  // Same register used twice
        ex_mem_rd_addr = 5'd7;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd0;
        mem_wb_reg_write = 1'b0;
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b10) begin
            $display("PASS: Both A and B from EX/MEM");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b (expected 2'b10, 2'b10)", forward_a, forward_b);
            fail_count++;
        end

        // Test 11: Both operands from MEM/WB
        $display("\n--- Test 11: Both operands from MEM/WB ---");
        id_ex_rs1_addr = 5'd8;
        id_ex_rs2_addr = 5'd8;
        ex_mem_rd_addr = 5'd0;
        ex_mem_reg_write = 1'b0;
        mem_wb_rd_addr = 5'd8;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b01 && forward_b == 2'b01) begin
            $display("PASS: Both A and B from MEM/WB");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b (expected 2'b01, 2'b01)", forward_a, forward_b);
            fail_count++;
        end

        // Test 12: Priority - both stages write same register (EX/MEM wins)
        $display("\n--- Test 12: Priority test for rs2 ---");
        id_ex_rs1_addr = 5'd1;
        id_ex_rs2_addr = 5'd9;
        ex_mem_rd_addr = 5'd9;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd9;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b00 && forward_b == 2'b10) begin
            $display("PASS: EX/MEM has priority for rs2");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 13: x0 in rs2 position
        $display("\n--- Test 13: x0 in rs2 position ---");
        id_ex_rs1_addr = 5'd10;
        id_ex_rs2_addr = 5'd0;  // x0
        ex_mem_rd_addr = 5'd0;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd10;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b01 && forward_b == 2'b00) begin
            $display("PASS: x0 not forwarded in rs2, rs1 forwarded from MEM/WB");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 14: MEM/WB reg_write disabled
        $display("\n--- Test 14: MEM/WB reg_write disabled ---");
        id_ex_rs1_addr = 5'd11;
        id_ex_rs2_addr = 5'd12;
        ex_mem_rd_addr = 5'd0;
        ex_mem_reg_write = 1'b0;
        mem_wb_rd_addr = 5'd11;
        mem_wb_reg_write = 1'b0;  // Disabled
        #1;
        if (forward_a == 2'b00 && forward_b == 2'b00) begin
            $display("PASS: No forward when MEM/WB reg_write=0");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 15: All registers at maximum value (x31)
        $display("\n--- Test 15: Maximum register x31 ---");
        id_ex_rs1_addr = 5'd31;
        id_ex_rs2_addr = 5'd31;
        ex_mem_rd_addr = 5'd31;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd0;
        mem_wb_reg_write = 1'b0;
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b10) begin
            $display("PASS: x31 forwarded correctly from EX/MEM");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 16: Complex scenario - different sources for each operand
        $display("\n--- Test 16: A from EX/MEM, B from MEM/WB (different regs) ---");
        id_ex_rs1_addr = 5'd13;
        id_ex_rs2_addr = 5'd14;
        ex_mem_rd_addr = 5'd13;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd14;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b01) begin
            $display("PASS: Different forwarding sources for each operand");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 17: Both reg_write disabled
        $display("\n--- Test 17: Both EX/MEM and MEM/WB reg_write disabled ---");
        id_ex_rs1_addr = 5'd15;
        id_ex_rs2_addr = 5'd16;
        ex_mem_rd_addr = 5'd15;
        ex_mem_reg_write = 1'b0;
        mem_wb_rd_addr = 5'd16;
        mem_wb_reg_write = 1'b0;
        #1;
        if (forward_a == 2'b00 && forward_b == 2'b00) begin
            $display("PASS: No forwarding when both reg_write disabled");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 18: Realistic RAW hazard sequence
        $display("\n--- Test 18: RAW hazard simulation (ADD-SUB dependency) ---");
        // Instruction 1 (EX/MEM): ADD x5, x1, x2  (writes x5)
        // Instruction 2 (ID/EX):  SUB x6, x5, x3  (reads x5)
        id_ex_rs1_addr = 5'd5;  // Needs x5 from previous instruction
        id_ex_rs2_addr = 5'd3;
        ex_mem_rd_addr = 5'd5;  // Previous instruction writes x5
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd0;
        mem_wb_reg_write = 1'b0;
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b00) begin
            $display("PASS: RAW hazard resolved via EX/MEM forwarding");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 19: Double dependency - same register from two instructions ago
        $display("\n--- Test 19: Double dependency (MEM/WB only) ---");
        // Instruction 1 (MEM/WB): ADD x7, x1, x2  (writes x7)
        // Instruction 2 (EX/MEM): OR  x8, x3, x4  (writes x8, no conflict)
        // Instruction 3 (ID/EX):  SUB x9, x7, x8  (reads x7 from 2 insts ago, x8 from 1 inst ago)
        id_ex_rs1_addr = 5'd7;
        id_ex_rs2_addr = 5'd8;
        ex_mem_rd_addr = 5'd8;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd7;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b01 && forward_b == 2'b10) begin
            $display("PASS: A from MEM/WB, B from EX/MEM");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        // Test 20: Edge case - register addresses 1 and 2
        $display("\n--- Test 20: Low register addresses (x1, x2) ---");
        id_ex_rs1_addr = 5'd1;
        id_ex_rs2_addr = 5'd2;
        ex_mem_rd_addr = 5'd1;
        ex_mem_reg_write = 1'b1;
        mem_wb_rd_addr = 5'd2;
        mem_wb_reg_write = 1'b1;
        #1;
        if (forward_a == 2'b10 && forward_b == 2'b01) begin
            $display("PASS: x1 from EX/MEM, x2 from MEM/WB");
            pass_count++;
        end else begin
            $display("FAIL: forward_a=%b, forward_b=%b", forward_a, forward_b);
            fail_count++;
        end

        $display("\n=== All Forwarding Unit Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
