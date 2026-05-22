// ============================================================================
// WB Stage Testbench
// ============================================================================

import riscv32i_pkg::*;

module tb_wb_stage;

    logic [31:0] mem_wb_alu_result;
    logic [31:0] mem_wb_mem_data;
    logic [31:0] mem_wb_pc_plus_4;
    logic [1:0]  mem_wb_reg_src;
    logic [31:0] wb_data;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    wb_stage dut (
        .mem_wb_alu_result(mem_wb_alu_result),
        .mem_wb_mem_data(mem_wb_mem_data),
        .mem_wb_pc_plus_4(mem_wb_pc_plus_4),
        .mem_wb_reg_src(mem_wb_reg_src),
        .wb_data(wb_data)
    );

    // Test sequence
    initial begin
        $display("=== WB Stage Test Start ===");

        // Test 1: Select ALU result
        $display("\n--- Test 1: Select ALU result ---");
        mem_wb_alu_result = 32'h1234_5678;
        mem_wb_mem_data = 32'hAAAA_AAAA;
        mem_wb_pc_plus_4 = 32'h0000_1004;
        mem_wb_reg_src = REG_SRC_ALU;
        #1;
        if (wb_data == 32'h1234_5678) begin
            $display("PASS: WB data = 0x%h (ALU)", wb_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x12345678, got 0x%h", wb_data);
            fail_count++;
        end

        // Test 2: Select memory data
        $display("\n--- Test 2: Select memory data ---");
        mem_wb_reg_src = REG_SRC_MEM;
        #1;
        if (wb_data == 32'hAAAA_AAAA) begin
            $display("PASS: WB data = 0x%h (MEM)", wb_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xAAAAAAAA, got 0x%h", wb_data);
            fail_count++;
        end

        // Test 3: Select PC + 4
        $display("\n--- Test 3: Select PC + 4 ---");
        mem_wb_reg_src = REG_SRC_PC_4;
        #1;
        if (wb_data == 32'h0000_1004) begin
            $display("PASS: WB data = 0x%h (PC+4)", wb_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x00001004, got 0x%h", wb_data);
            fail_count++;
        end

        // Test 4: Different values
        $display("\n--- Test 4: Different ALU result ---");
        mem_wb_alu_result = 32'hDEAD_BEEF;
        mem_wb_reg_src = REG_SRC_ALU;
        #1;
        if (wb_data == 32'hDEAD_BEEF) begin
            $display("PASS: WB data = 0x%h", wb_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xDEADBEEF, got 0x%h", wb_data);
            fail_count++;
        end

        $display("\n=== All WB Stage Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
