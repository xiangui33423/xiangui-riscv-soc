// ============================================================================
// EX/MEM Pipeline Register Testbench
// ============================================================================

module tb_ex_mem_regs;

    logic        clk;
    logic        rst_n;
    logic        stall_mem;
    logic [31:0] alu_result_ex;
    logic [31:0] id_ex_pc_plus_4;
    logic [31:0] id_ex_rs2_data;
    logic [4:0]  id_ex_rd_addr;
    logic        id_ex_mem_read;
    logic        id_ex_mem_write;
    logic [2:0]  id_ex_mem_size;
    logic        id_ex_mem_unsigned;
    logic        id_ex_reg_write;
    logic [1:0]  id_ex_reg_src;
    logic        id_ex_valid;
    logic [31:0] ex_mem_alu_result;
    logic [31:0] ex_mem_pc_plus_4;
    logic [31:0] ex_mem_rs2_data;
    logic [4:0]  ex_mem_rd_addr;
    logic        ex_mem_mem_read;
    logic        ex_mem_mem_write;
    logic [2:0]  ex_mem_mem_size;
    logic        ex_mem_mem_unsigned;
    logic        ex_mem_reg_write;
    logic [1:0]  ex_mem_reg_src;
    logic        ex_mem_valid;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    ex_mem_regs dut (
        .clk(clk),
        .rst_n(rst_n),
        .stall_mem(stall_mem),
        .alu_result_ex(alu_result_ex),
        .id_ex_pc_plus_4(id_ex_pc_plus_4),
        .rs2_forwarded_ex(id_ex_rs2_data),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_mem_read(id_ex_mem_read),
        .id_ex_mem_write(id_ex_mem_write),
        .id_ex_mem_size(id_ex_mem_size),
        .id_ex_mem_unsigned(id_ex_mem_unsigned),
        .id_ex_reg_write(id_ex_reg_write),
        .id_ex_reg_src(id_ex_reg_src),
        .id_ex_valid(id_ex_valid),
        .ex_mem_alu_result(ex_mem_alu_result),
        .ex_mem_pc_plus_4(ex_mem_pc_plus_4),
        .ex_mem_rs2_data(ex_mem_rs2_data),
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_mem_read(ex_mem_mem_read),
        .ex_mem_mem_write(ex_mem_mem_write),
        .ex_mem_mem_size(ex_mem_mem_size),
        .ex_mem_mem_unsigned(ex_mem_mem_unsigned),
        .ex_mem_reg_write(ex_mem_reg_write),
        .ex_mem_reg_src(ex_mem_reg_src),
        .ex_mem_valid(ex_mem_valid)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test sequence
    initial begin
        $display("=== EX/MEM Pipeline Register Test Start ===");

        // Initialize
        rst_n = 0;
        stall_mem = 0;
        alu_result_ex = 0;
        id_ex_pc_plus_4 = 0;
        id_ex_rs2_data = 0;
        id_ex_rd_addr = 0;
        id_ex_mem_read = 0;
        id_ex_mem_write = 0;
        id_ex_mem_size = 0;
        id_ex_mem_unsigned = 0;
        id_ex_reg_write = 0;
        id_ex_reg_src = 0;
        id_ex_valid = 0;
        #20;
        rst_n = 1;
        @(posedge clk);

        // Test 1: Basic ALU result transfer
        $display("\n--- Test 1: Basic ALU result transfer ---");
        alu_result_ex = 32'hDEADBEEF;
        id_ex_pc_plus_4 = 32'h0000_0044;
        id_ex_rd_addr = 5'd7;
        id_ex_reg_write = 1'b1;
        id_ex_reg_src = 2'b00;  // ALU result
        id_ex_valid = 1'b1;
        @(posedge clk);
        #1;
        if (ex_mem_alu_result == 32'hDEADBEEF && ex_mem_pc_plus_4 == 32'h0000_0044 &&
            ex_mem_rd_addr == 5'd7 &&
            ex_mem_reg_write == 1'b1 && ex_mem_valid == 1'b1) begin
            $display("PASS: ALU result transferred correctly");
            pass_count++;
        end else begin
            $display("FAIL: Data mismatch");
            fail_count++;
        end

        // Test 2: Load instruction signals
        $display("\n--- Test 2: Load instruction signals ---");
        alu_result_ex = 32'h0000_1000;  // Memory address
        id_ex_mem_read = 1'b1;
        id_ex_mem_write = 1'b0;
        id_ex_mem_size = 3'b010;  // Word
        id_ex_mem_unsigned = 1'b0;
        id_ex_reg_src = 2'b01;  // Memory data
        @(posedge clk);
        #1;
        if (ex_mem_alu_result == 32'h0000_1000 && ex_mem_mem_read == 1'b1 &&
            ex_mem_mem_write == 1'b0 && ex_mem_mem_size == 3'b010 &&
            ex_mem_reg_src == 2'b01) begin
            $display("PASS: Load signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Load signals mismatch");
            fail_count++;
        end

        // Test 3: Store instruction signals
        $display("\n--- Test 3: Store instruction signals ---");
        alu_result_ex = 32'h0000_2000;  // Memory address
        id_ex_rs2_data = 32'h12345678;  // Data to store
        id_ex_rd_addr = 5'd0;
        id_ex_mem_read = 1'b0;
        id_ex_mem_write = 1'b1;
        id_ex_mem_size = 3'b010;  // Word
        id_ex_reg_write = 1'b0;  // No register write for store
        @(posedge clk);
        #1;
        if (ex_mem_alu_result == 32'h0000_2000 && ex_mem_rs2_data == 32'h12345678 &&
            ex_mem_mem_write == 1'b1 && ex_mem_mem_read == 1'b0 &&
            ex_mem_reg_write == 1'b0) begin
            $display("PASS: Store signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Store signals mismatch");
            fail_count++;
        end

        // Test 4: Load byte unsigned
        $display("\n--- Test 4: Load byte unsigned ---");
        alu_result_ex = 32'h0000_3000;
        id_ex_mem_read = 1'b1;
        id_ex_mem_write = 1'b0;
        id_ex_mem_size = 3'b000;  // Byte
        id_ex_mem_unsigned = 1'b1;  // Unsigned
        id_ex_reg_write = 1'b1;
        @(posedge clk);
        #1;
        if (ex_mem_mem_size == 3'b000 && ex_mem_mem_unsigned == 1'b1) begin
            $display("PASS: Byte unsigned signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Byte unsigned signals mismatch");
            fail_count++;
        end

        // Test 5: Load half signed
        $display("\n--- Test 5: Load half signed ---");
        alu_result_ex = 32'h0000_4000;
        id_ex_mem_size = 3'b001;  // Half
        id_ex_mem_unsigned = 1'b0;  // Signed
        @(posedge clk);
        #1;
        if (ex_mem_mem_size == 3'b001 && ex_mem_mem_unsigned == 1'b0) begin
            $display("PASS: Half signed signals correct");
            pass_count++;
        end else begin
            $display("FAIL: Half signed signals mismatch");
            fail_count++;
        end

        // Test 6: Stall behavior
        $display("\n--- Test 6: Stall behavior ---");
        stall_mem = 1'b1;
        alu_result_ex = 32'h0000_9999;
        id_ex_rd_addr = 5'd15;
        @(posedge clk);
        #1;
        if (ex_mem_alu_result == 32'h0000_4000 && ex_mem_rd_addr != 5'd15) begin
            $display("PASS: Data held during stall");
            pass_count++;
        end else begin
            $display("FAIL: Data changed during stall");
            fail_count++;
        end

        // Test 7: Release stall
        $display("\n--- Test 7: Release stall ---");
        stall_mem = 1'b0;
        @(posedge clk);
        #1;
        if (ex_mem_alu_result == 32'h0000_9999 && ex_mem_rd_addr == 5'd15) begin
            $display("PASS: Data updated after stall release");
            pass_count++;
        end else begin
            $display("FAIL: Data not updated correctly");
            fail_count++;
        end

        // Test 8: Valid signal propagation
        $display("\n--- Test 8: Valid signal propagation ---");
        id_ex_valid = 1'b0;
        alu_result_ex = 32'h5555_5555;
        @(posedge clk);
        #1;
        if (ex_mem_valid == 1'b0) begin
            $display("PASS: Valid=0 propagated");
            pass_count++;
        end else begin
            $display("FAIL: Valid should be 0");
            fail_count++;
        end

        // Test 9: Multiple consecutive transfers
        $display("\n--- Test 9: Multiple consecutive transfers ---");
        id_ex_valid = 1'b1;
        for (int i = 0; i < 5; i++) begin
            alu_result_ex = 32'h1000 + (i * 4);
            id_ex_rd_addr = 5'd1 + i;
            @(posedge clk);
            #1;
            if (ex_mem_alu_result != (32'h1000 + (i * 4))) begin
                $display("FAIL: Transfer %0d failed", i);
                fail_count++;
                break;
            end
            if (i == 4) begin
                $display("PASS: All consecutive transfers succeeded");
                pass_count++;
            end
        end

        // Test 10: Reset clears pipeline
        $display("\n--- Test 10: Reset behavior ---");
        rst_n = 0;
        @(posedge clk);
        #1;
        if (ex_mem_alu_result == 32'h0 && ex_mem_mem_read == 1'b0 &&
            ex_mem_mem_write == 1'b0 && ex_mem_reg_write == 1'b0 && ex_mem_valid == 1'b0) begin
            $display("PASS: Reset cleared pipeline register");
            pass_count++;
        end else begin
            $display("FAIL: Reset did not clear properly");
            fail_count++;
        end

        #50;

        $display("\n=== All EX/MEM Pipeline Register Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
