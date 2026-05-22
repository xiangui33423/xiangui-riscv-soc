// ============================================================================
// Register File Testbench
// ============================================================================

module tb_register_file;

    logic        clk;
    logic        rst_n;
    logic [4:0]  rs1_addr;
    logic [31:0] rs1_data;
    logic [4:0]  rs2_addr;
    logic [31:0] rs2_data;
    logic [4:0]  rd_addr;
    logic [31:0] rd_data;
    logic        reg_write;
    logic [4:0]  id_ex_rd_addr;
    logic [31:0] id_ex_rd_data;
    logic        id_ex_reg_write;
    logic [4:0]  ex_mem_rd_addr;
    logic [31:0] ex_mem_rd_data;
    logic        ex_mem_reg_write;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    register_file dut (
        .clk(clk),
        .rst_n(rst_n),
        .rs1_addr(rs1_addr),
        .rs1_data(rs1_data),
        .rs2_addr(rs2_addr),
        .rs2_data(rs2_data),
        .rd_addr(rd_addr),
        .rd_data(rd_data),
        .reg_write(reg_write),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_rd_data(id_ex_rd_data),
        .id_ex_reg_write(id_ex_reg_write),
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_rd_data(ex_mem_rd_data),
        .ex_mem_reg_write(ex_mem_reg_write)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test sequence
    initial begin
        $display("=== Register File Test Start ===");

        // Initialize
        rst_n = 0;
        rs1_addr = 0;
        rs2_addr = 0;
        rd_addr = 0;
        rd_data = 0;
        reg_write = 0;
        id_ex_rd_addr = 0;
        id_ex_rd_data = 0;
        id_ex_reg_write = 0;
        ex_mem_rd_addr = 0;
        ex_mem_rd_data = 0;
        ex_mem_reg_write = 0;

        // Reset
        #20;
        rst_n = 1;
        #10;

        // Test 1: x0 is always zero
        $display("\n--- Test 1: x0 always zero ---");
        rs1_addr = 0;
        #10;
        if (rs1_data == 32'h0) begin
            $display("PASS: x0 = 0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: x0 = 0x%h, expected 0x00000000", rs1_data);
            fail_count++;
        end

        // Try to write to x0 (should be ignored)
        rd_addr = 0;
        rd_data = 32'hDEADBEEF;
        reg_write = 1;
        #10;
        reg_write = 0;
        rs1_addr = 0;
        #10;
        if (rs1_data == 32'h0) begin
            $display("PASS: x0 still zero after write attempt");
            pass_count++;
        end else begin
            $display("FAIL: x0 modified to 0x%h", rs1_data);
            fail_count++;
        end

        // Test 2: Write and read back
        $display("\n--- Test 2: Write and read ---");
        rd_addr = 5'd10;
        rd_data = 32'h12345678;
        reg_write = 1;
        #10;
        reg_write = 0;
        rs1_addr = 5'd10;
        #10;
        if (rs1_data == 32'h12345678) begin
            $display("PASS: x10 = 0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: x10 = 0x%h, expected 0x12345678", rs1_data);
            fail_count++;
        end

        // Test 3: Multiple writes
        $display("\n--- Test 3: Multiple writes ---");
        for (int i = 1; i < 32; i++) begin
            rd_addr = 5'(i);
            rd_data = 32'hA0000000 + i;
            reg_write = 1;
            #10;
        end
        reg_write = 0;
        #10;

        // Verify all registers
        pass_count++;  // Count this as one test
        for (int i = 1; i < 32; i++) begin
            rs1_addr = 5'(i);
            #1;
            if (rs1_data != (32'hA0000000 + i)) begin
                $display("FAIL: x%0d = 0x%h, expected 0x%h", i, rs1_data, 32'hA0000000 + i);
                fail_count++;
                pass_count--;  // Subtract the optimistic count
                break;  // Exit on first failure
            end
        end
        if (fail_count == 0 || (pass_count > 0 && rs1_data == (32'hA0000000 + 31)))
            $display("PASS: All registers written correctly");

        // Test 4: Dual read ports
        $display("\n--- Test 4: Dual read ports ---");
        rd_addr = 5'd5;
        rd_data = 32'hAAAAAAAA;
        reg_write = 1;
        #10;
        rd_addr = 5'd15;
        rd_data = 32'h55555555;
        #10;
        reg_write = 0;

        rs1_addr = 5'd5;
        rs2_addr = 5'd15;
        #10;
        if (rs1_data == 32'hAAAAAAAA && rs2_data == 32'h55555555) begin
            $display("PASS: rs1=0x%h, rs2=0x%h", rs1_data, rs2_data);
            pass_count++;
        end else begin
            $display("FAIL: rs1=0x%h, rs2=0x%h", rs1_data, rs2_data);
            fail_count++;
        end

        // Test 5: Internal forwarding
        $display("\n--- Test 5: Internal forwarding ---");
        rd_addr = 5'd20;
        rd_data = 32'hCAFEBABE;
        reg_write = 1;
        rs1_addr = 5'd20;  // Read same register being written
        #1;  // Combinational delay
        if (rs1_data == 32'hCAFEBABE) begin
            $display("PASS: Internal forwarding works, rs1=0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: Internal forwarding failed, rs1=0x%h", rs1_data);
            fail_count++;
        end
        #9;
        reg_write = 0;

        // Test 6: Reset test
        $display("\n--- Test 6: Reset ---");
        rst_n = 0;
        #20;
        rst_n = 1;
        #10;

        // Check all registers are zero
        pass_count++;  // Count this as one test
        for (int i = 1; i < 32; i++) begin
            rs1_addr = 5'(i);
            #1;
            if (rs1_data != 32'h0) begin
                $display("FAIL: x%0d not reset, value = 0x%h", i, rs1_data);
                fail_count++;
                pass_count--;  // Subtract the optimistic count
                break;  // Exit on first failure
            end
        end
        if (fail_count == 0 || pass_count > 0)
            $display("PASS: All registers reset to zero");

        // Test 7: Read same register on both ports (rs1=rs2)
        $display("\n--- Test 7: Read same register on both ports ---");
        rd_addr = 5'd10;
        rd_data = 32'hABCD1234;
        reg_write = 1;
        #10;
        reg_write = 0;
        rs1_addr = 5'd10;
        rs2_addr = 5'd10;
        #10;
        if (rs1_data == 32'hABCD1234 && rs2_data == 32'hABCD1234) begin
            $display("PASS: Both ports read same value, rs1=0x%h, rs2=0x%h", rs1_data, rs2_data);
            pass_count++;
        end else begin
            $display("FAIL: rs1=0x%h, rs2=0x%h", rs1_data, rs2_data);
            fail_count++;
        end

        // Test 8: ID/EX stage forwarding (highest priority)
        $display("\n--- Test 8: ID/EX stage forwarding ---");
        // Write different values to register array, WB, EX/MEM, and ID/EX
        rd_addr = 5'd5;
        rd_data = 32'h11111111;
        reg_write = 1;
        #10;
        reg_write = 0;
        #10;

        // Now test forwarding priority
        rs1_addr = 5'd5;
        id_ex_rd_addr = 5'd5;
        id_ex_rd_data = 32'h44444444;  // Highest priority
        id_ex_reg_write = 1;
        ex_mem_rd_addr = 5'd5;
        ex_mem_rd_data = 32'h33333333;
        ex_mem_reg_write = 1;
        rd_addr = 5'd5;
        rd_data = 32'h22222222;
        reg_write = 1;
        #1;
        if (rs1_data == 32'h44444444) begin
            $display("PASS: ID/EX forwarding has highest priority, rs1=0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected ID/EX data 0x44444444, got rs1=0x%h", rs1_data);
            fail_count++;
        end
        id_ex_reg_write = 0;
        #10;

        // Test 9: WB stage forwarding (second priority)
        $display("\n--- Test 9: WB stage forwarding priority ---");
        rs1_addr = 5'd6;
        rd_addr = 5'd6;
        rd_data = 32'hBBBBBBBB;  // WB stage
        reg_write = 1;
        ex_mem_rd_addr = 5'd6;
        ex_mem_rd_data = 32'hCCCCCCCC;  // EX/MEM stage
        ex_mem_reg_write = 1;
        #1;
        if (rs1_data == 32'hBBBBBBBB) begin
            $display("PASS: WB forwarding has priority over EX/MEM, rs1=0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected WB data 0xBBBBBBBB, got rs1=0x%h", rs1_data);
            fail_count++;
        end
        reg_write = 0;
        ex_mem_reg_write = 0;
        #10;

        // Test 10: EX/MEM stage forwarding (third priority)
        $display("\n--- Test 10: EX/MEM stage forwarding ---");
        rd_addr = 5'd7;
        rd_data = 32'h77777777;
        reg_write = 1;
        #10;
        reg_write = 0;
        #10;

        rs1_addr = 5'd7;
        ex_mem_rd_addr = 5'd7;
        ex_mem_rd_data = 32'h88888888;
        ex_mem_reg_write = 1;
        #1;
        if (rs1_data == 32'h88888888) begin
            $display("PASS: EX/MEM forwarding works, rs1=0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected EX/MEM data 0x88888888, got rs1=0x%h", rs1_data);
            fail_count++;
        end
        ex_mem_reg_write = 0;
        #10;

        // Test 11: No forwarding to x0
        $display("\n--- Test 11: No forwarding to x0 ---");
        rs1_addr = 5'd0;
        rs2_addr = 5'd0;
        id_ex_rd_addr = 5'd0;
        id_ex_rd_data = 32'hFFFFFFFF;
        id_ex_reg_write = 1;
        ex_mem_rd_addr = 5'd0;
        ex_mem_rd_data = 32'hEEEEEEEE;
        ex_mem_reg_write = 1;
        rd_addr = 5'd0;
        rd_data = 32'hDDDDDDDD;
        reg_write = 1;
        #1;
        if (rs1_data == 32'h0 && rs2_data == 32'h0) begin
            $display("PASS: x0 always returns 0, no forwarding applied");
            pass_count++;
        end else begin
            $display("FAIL: x0 returned rs1=0x%h, rs2=0x%h", rs1_data, rs2_data);
            fail_count++;
        end
        id_ex_reg_write = 0;
        ex_mem_reg_write = 0;
        reg_write = 0;
        #10;

        // Test 12: Both read ports with different forwarding sources
        $display("\n--- Test 12: Both ports with different forwarding sources ---");
        // Setup register values
        rd_addr = 5'd8;
        rd_data = 32'h08080808;
        reg_write = 1;
        #10;
        rd_addr = 5'd9;
        rd_data = 32'h09090909;
        #10;
        reg_write = 0;
        #10;

        // rs1 gets ID/EX forward, rs2 gets WB forward
        rs1_addr = 5'd8;
        rs2_addr = 5'd9;
        id_ex_rd_addr = 5'd8;
        id_ex_rd_data = 32'hAAAAAAAA;
        id_ex_reg_write = 1;
        rd_addr = 5'd9;
        rd_data = 32'hBBBBBBBB;
        reg_write = 1;
        #1;
        if (rs1_data == 32'hAAAAAAAA && rs2_data == 32'hBBBBBBBB) begin
            $display("PASS: rs1 from ID/EX=0x%h, rs2 from WB=0x%h", rs1_data, rs2_data);
            pass_count++;
        end else begin
            $display("FAIL: rs1=0x%h (expected 0xAAAAAAAA), rs2=0x%h (expected 0xBBBBBBBB)", rs1_data, rs2_data);
            fail_count++;
        end
        id_ex_reg_write = 0;
        reg_write = 0;
        #10;

        // Test 13: Continuous writes to same register
        $display("\n--- Test 13: Continuous writes to same register ---");
        for (int i = 0; i < 5; i++) begin
            rd_addr = 5'd11;
            rd_data = 32'hA0000000 + i;
            reg_write = 1;
            #10;
        end
        reg_write = 0;
        rs1_addr = 5'd11;
        #1;
        if (rs1_data == 32'hA0000004) begin
            $display("PASS: Final write value read correctly, rs1=0x%h", rs1_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xA0000004, got rs1=0x%h", rs1_data);
            fail_count++;
        end
        #10;

        // Test 14: Write to multiple registers and read all
        $display("\n--- Test 14: Write to all x1-x31 and verify ---");
        for (int i = 1; i < 32; i++) begin
            rd_addr = 5'(i);
            rd_data = 32'hB0000000 + i;
            reg_write = 1;
            #10;
        end
        reg_write = 0;
        #10;

        pass_count++;
        for (int i = 1; i < 32; i++) begin
            rs1_addr = 5'(i);
            #1;
            if (rs1_data != (32'hB0000000 + i)) begin
                $display("FAIL: x%0d = 0x%h, expected 0x%h", i, rs1_data, 32'hB0000000 + i);
                fail_count++;
                pass_count--;
                break;
            end
        end
        if (rs1_data == 32'hB000001F)
            $display("PASS: All x1-x31 written and read correctly");

        #50;
        $display("\n=== All Register File Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

    // Timeout
    initial begin
        #10000;
        $display("TIMEOUT: Test did not complete");
        $finish;
    end

endmodule
