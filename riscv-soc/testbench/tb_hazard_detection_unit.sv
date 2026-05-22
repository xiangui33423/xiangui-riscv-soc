// ============================================================================
// Hazard Detection Unit Testbench
// ============================================================================

module tb_hazard_detection_unit;

    logic [4:0]  id_rs1_addr;
    logic [4:0]  id_rs2_addr;
    logic [4:0]  id_ex_rd_addr;
    logic        id_ex_mem_read;
    logic        branch_taken;
    logic        jump;
    logic        stall_if;
    logic        stall_id;
    logic        flush_if;
    logic        flush_id;
    logic        flush_ex;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    hazard_detection_unit dut (
        .id_rs1_addr(id_rs1_addr),
        .id_rs2_addr(id_rs2_addr),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_mem_read(id_ex_mem_read),
        .branch_taken(branch_taken),
        .jump(jump),
        .stall_if(stall_if),
        .stall_id(stall_id),
        .flush_if(flush_if),
        .flush_id(flush_id),
        .flush_ex(flush_ex)
    );

    // Test sequence
    initial begin
        $display("=== Hazard Detection Unit Test Start ===");

        // Initialize
        id_rs1_addr = 5'h0;
        id_rs2_addr = 5'h0;
        id_ex_rd_addr = 5'h0;
        id_ex_mem_read = 1'b0;
        branch_taken = 1'b0;
        jump = 1'b0;
        #1;

        // Test 1: No hazard
        $display("\n--- Test 1: No hazard ---");
        id_rs1_addr = 5'd1;
        id_rs2_addr = 5'd2;
        id_ex_rd_addr = 5'd3;
        id_ex_mem_read = 1'b0;
        branch_taken = 1'b0;
        jump = 1'b0;
        #1;
        if (!stall_if && !stall_id && !flush_if && !flush_id && !flush_ex) begin
            $display("PASS: No hazard signals asserted");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_if=%b, flush_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_if, flush_id, flush_ex);
            fail_count++;
        end

        // Test 2: Load-use hazard on rs1
        $display("\n--- Test 2: Load-use hazard on rs1 ---");
        id_rs1_addr = 5'd5;
        id_rs2_addr = 5'd6;
        id_ex_rd_addr = 5'd5;  // Match rs1
        id_ex_mem_read = 1'b1;  // LOAD instruction
        #1;
        if (stall_if && stall_id && flush_ex && !flush_if && !flush_id) begin
            $display("PASS: Load-use hazard detected on rs1");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_ex);
            fail_count++;
        end

        // Test 3: Load-use hazard on rs2
        $display("\n--- Test 3: Load-use hazard on rs2 ---");
        id_rs1_addr = 5'd7;
        id_rs2_addr = 5'd8;
        id_ex_rd_addr = 5'd8;  // Match rs2
        id_ex_mem_read = 1'b1;  // LOAD instruction
        #1;
        if (stall_if && stall_id && flush_ex) begin
            $display("PASS: Load-use hazard detected on rs2");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_ex);
            fail_count++;
        end

        // Test 4: No hazard when rd is x0
        $display("\n--- Test 4: No hazard when rd is x0 ---");
        id_rs1_addr = 5'd0;
        id_rs2_addr = 5'd1;
        id_ex_rd_addr = 5'd0;  // x0 cannot be written
        id_ex_mem_read = 1'b1;
        #1;
        if (!stall_if && !stall_id && !flush_ex) begin
            $display("PASS: No hazard for x0");
            pass_count++;
        end else begin
            $display("FAIL: Stall signals asserted for x0");
            fail_count++;
        end

        // Test 5: No hazard when not a load
        $display("\n--- Test 5: No load-use hazard when mem_read=0 ---");
        id_rs1_addr = 5'd10;
        id_rs2_addr = 5'd11;
        id_ex_rd_addr = 5'd10;  // Match rs1
        id_ex_mem_read = 1'b0;  // NOT a LOAD
        #1;
        if (!stall_if && !stall_id && !flush_ex) begin
            $display("PASS: No hazard when not a load");
            pass_count++;
        end else begin
            $display("FAIL: Hazard detected for non-load instruction");
            fail_count++;
        end

        // Test 6: Control hazard - branch taken
        $display("\n--- Test 6: Control hazard - branch taken ---");
        id_rs1_addr = 5'd1;
        id_rs2_addr = 5'd2;
        id_ex_rd_addr = 5'd3;
        id_ex_mem_read = 1'b0;
        branch_taken = 1'b1;
        jump = 1'b0;
        #1;
        if (flush_if && flush_id && !stall_if && !stall_id) begin
            $display("PASS: Branch taken flushes IF and ID");
            pass_count++;
        end else begin
            $display("FAIL: flush_if=%b, flush_id=%b, stall_if=%b, stall_id=%b",
                   flush_if, flush_id, stall_if, stall_id);
            fail_count++;
        end

        // Test 7: Control hazard - jump
        $display("\n--- Test 7: Control hazard - jump ---");
        branch_taken = 1'b0;
        jump = 1'b1;
        #1;
        if (flush_if && flush_id && !stall_if && !stall_id) begin
            $display("PASS: Jump flushes IF and ID");
            pass_count++;
        end else begin
            $display("FAIL: flush_if=%b, flush_id=%b",
                   flush_if, flush_id);
            fail_count++;
        end

        // Test 8: Both branch and jump (should still flush)
        $display("\n--- Test 8: Both branch and jump ---");
        branch_taken = 1'b1;
        jump = 1'b1;
        #1;
        if (flush_if && flush_id) begin
            $display("PASS: Both branch and jump flush IF and ID");
            pass_count++;
        end else begin
            $display("FAIL: flush_if=%b, flush_id=%b",
                   flush_if, flush_id);
            fail_count++;
        end

        // Test 9: Load-use with different registers (no hazard)
        $display("\n--- Test 9: Load with different registers ---");
        id_rs1_addr = 5'd12;
        id_rs2_addr = 5'd13;
        id_ex_rd_addr = 5'd14;  // Different from rs1 and rs2
        id_ex_mem_read = 1'b1;
        branch_taken = 1'b0;
        jump = 1'b0;
        #1;
        if (!stall_if && !stall_id && !flush_ex) begin
            $display("PASS: No hazard when registers don't match");
            pass_count++;
        end else begin
            $display("FAIL: Hazard detected incorrectly");
            fail_count++;
        end

        // Test 10: Load-use hazard on both rs1 and rs2
        $display("\n--- Test 10: Load-use hazard on both operands ---");
        id_rs1_addr = 5'd15;
        id_rs2_addr = 5'd16;
        id_ex_rd_addr = 5'd15;  // Match rs1 (rs2 different)
        id_ex_mem_read = 1'b1;
        #1;
        if (stall_if && stall_id && flush_ex) begin
            $display("PASS: Hazard detected when one operand matches");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_ex);
            fail_count++;
        end

        // Test 11: Both rs1 and rs2 same as rd (load-use)
        $display("\n--- Test 11: Both rs1 and rs2 match rd ---");
        id_rs1_addr = 5'd20;
        id_rs2_addr = 5'd20;  // Same as rs1
        id_ex_rd_addr = 5'd20;  // Match both
        id_ex_mem_read = 1'b1;
        branch_taken = 1'b0;
        jump = 1'b0;
        #1;
        if (stall_if && stall_id && flush_ex) begin
            $display("PASS: Hazard detected when both operands match");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_ex);
            fail_count++;
        end

        // Test 12: Maximum register addresses (x31)
        $display("\n--- Test 12: Load-use with x31 ---");
        id_rs1_addr = 5'd31;
        id_rs2_addr = 5'd30;
        id_ex_rd_addr = 5'd31;
        id_ex_mem_read = 1'b1;
        #1;
        if (stall_if && stall_id && flush_ex) begin
            $display("PASS: Hazard detected for x31");
            pass_count++;
        end else begin
            $display("FAIL: Hazard not detected for x31");
            fail_count++;
        end

        // Test 13: Priority test - load-use and control hazard both occur
        // Note: In real hardware, control hazard might override load-use
        $display("\n--- Test 13: Load-use + control hazard ---");
        id_rs1_addr = 5'd21;
        id_rs2_addr = 5'd22;
        id_ex_rd_addr = 5'd21;
        id_ex_mem_read = 1'b1;
        branch_taken = 1'b1;
        jump = 1'b0;
        #1;
        // Both should be active
        if (stall_if && stall_id && flush_if && flush_id && flush_ex) begin
            $display("PASS: Both load-use and control hazard signals active");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_if=%b, flush_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_if, flush_id, flush_ex);
            fail_count++;
        end

        // Test 14: rs1=x0, rs2 has hazard
        $display("\n--- Test 14: rs1=x0, rs2 has load-use hazard ---");
        id_rs1_addr = 5'd0;
        id_rs2_addr = 5'd23;
        id_ex_rd_addr = 5'd23;
        id_ex_mem_read = 1'b1;
        branch_taken = 1'b0;
        jump = 1'b0;
        #1;
        if (stall_if && stall_id && flush_ex) begin
            $display("PASS: Hazard detected on rs2 even when rs1=x0");
            pass_count++;
        end else begin
            $display("FAIL: stall_if=%b, stall_id=%b, flush_ex=%b",
                   stall_if, stall_id, flush_ex);
            fail_count++;
        end

        // Test 15: Rapid hazard changes
        $display("\n--- Test 15: Rapid state transitions ---");
        // No hazard -> load-use -> no hazard -> branch
        id_rs1_addr = 5'd25;
        id_rs2_addr = 5'd26;
        id_ex_rd_addr = 5'd27;
        id_ex_mem_read = 1'b0;
        branch_taken = 1'b0;
        jump = 1'b0;
        #1;
        if (!stall_if && !flush_if) begin
            // Load-use hazard
            id_ex_rd_addr = 5'd25;
            id_ex_mem_read = 1'b1;
            #1;
            if (stall_if && stall_id && flush_ex) begin
                // No hazard again
                id_ex_mem_read = 1'b0;
                #1;
                if (!stall_if && !flush_if) begin
                    // Branch
                    branch_taken = 1'b1;
                    #1;
                    if (flush_if && flush_id) begin
                        $display("PASS: Rapid state transitions work correctly");
                        pass_count++;
                    end else begin
                        $display("FAIL: Branch flush failed");
                        fail_count++;
                    end
                end else begin
                    $display("FAIL: Failed to clear hazard");
                    fail_count++;
                end
            end else begin
                $display("FAIL: Load-use not detected");
                fail_count++;
            end
        end else begin
            $display("FAIL: Initial state has hazard");
            fail_count++;
        end

        $display("\n=== All Hazard Detection Unit Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
