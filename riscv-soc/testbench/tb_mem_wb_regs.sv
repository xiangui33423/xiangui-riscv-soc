// ============================================================================
// MEM/WB Pipeline Register Testbench
// ============================================================================

module tb_mem_wb_regs;

    logic        clk;
    logic        rst_n;
    logic        stall_mem;
    logic [31:0] ex_mem_alu_result;
    logic [31:0] mem_data_mem;
    logic [31:0] id_ex_pc_plus_4;
    logic [4:0]  ex_mem_rd_addr;
    logic        ex_mem_reg_write;
    logic [1:0]  ex_mem_reg_src;
    logic        ex_mem_valid;
    logic [31:0] mem_wb_alu_result;
    logic [31:0] mem_wb_mem_data;
    logic [31:0] mem_wb_pc_plus_4;
    logic [4:0]  mem_wb_rd_addr;
    logic        mem_wb_reg_write;
    logic [1:0]  mem_wb_reg_src;
    logic        mem_wb_valid;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    mem_wb_regs dut (
        .clk(clk),
        .rst_n(rst_n),
        .stall_mem(stall_mem),
        .ex_mem_alu_result(ex_mem_alu_result),
        .mem_data_mem(mem_data_mem),
        .id_ex_pc_plus_4(id_ex_pc_plus_4),
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_reg_write(ex_mem_reg_write),
        .ex_mem_reg_src(ex_mem_reg_src),
        .ex_mem_valid(ex_mem_valid),
        .mem_wb_alu_result(mem_wb_alu_result),
        .mem_wb_mem_data(mem_wb_mem_data),
        .mem_wb_pc_plus_4(mem_wb_pc_plus_4),
        .mem_wb_rd_addr(mem_wb_rd_addr),
        .mem_wb_reg_write(mem_wb_reg_write),
        .mem_wb_reg_src(mem_wb_reg_src),
        .mem_wb_valid(mem_wb_valid)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test sequence
    initial begin
        $display("=== MEM/WB Pipeline Register Test Start ===");

        // Initialize
        rst_n = 0;
        stall_mem = 0;
        ex_mem_alu_result = 0;
        mem_data_mem = 0;
        id_ex_pc_plus_4 = 0;
        ex_mem_rd_addr = 0;
        ex_mem_reg_write = 0;
        ex_mem_reg_src = 0;
        ex_mem_valid = 0;
        #20;
        rst_n = 1;
        @(posedge clk);

        // Test 1: ALU result writeback
        $display("\n--- Test 1: ALU result writeback ---");
        ex_mem_alu_result = 32'hABCD_1234;
        ex_mem_rd_addr = 5'd3;
        ex_mem_reg_write = 1'b1;
        ex_mem_reg_src = 2'b00;  // ALU result
        ex_mem_valid = 1'b1;
        @(posedge clk);
        #1;
        if (mem_wb_alu_result == 32'hABCD_1234 && mem_wb_rd_addr == 5'd3 &&
            mem_wb_reg_write == 1'b1 && mem_wb_reg_src == 2'b00 && mem_wb_valid == 1'b1) begin
            $display("PASS: ALU result writeback correct");
            pass_count++;
        end else begin
            $display("FAIL: Data mismatch");
            fail_count++;
        end

        // Test 2: Memory data writeback
        $display("\n--- Test 2: Memory data writeback ---");
        ex_mem_alu_result = 32'h0000_2000;  // Address used
        mem_data_mem = 32'h5555_AAAA;  // Loaded data
        ex_mem_rd_addr = 5'd5;
        ex_mem_reg_write = 1'b1;
        ex_mem_reg_src = 2'b01;  // Memory data
        @(posedge clk);
        #1;
        if (mem_wb_mem_data == 32'h5555_AAAA && mem_wb_rd_addr == 5'd5 &&
            mem_wb_reg_src == 2'b01 && mem_wb_reg_write == 1'b1) begin
            $display("PASS: Memory data writeback correct");
            pass_count++;
        end else begin
            $display("FAIL: Memory data mismatch");
            fail_count++;
        end

        // Test 3: PC+4 writeback (JAL/JALR)
        $display("\n--- Test 3: PC+4 writeback (JAL) ---");
        ex_mem_alu_result = 32'h0000_3100;  // Jump target (not written back)
        id_ex_pc_plus_4 = 32'h0000_1004;  // Return address
        ex_mem_rd_addr = 5'd1;  // ra (return address register)
        ex_mem_reg_write = 1'b1;
        ex_mem_reg_src = 2'b10;  // PC+4
        @(posedge clk);
        #1;
        if (mem_wb_pc_plus_4 == 32'h0000_1004 && mem_wb_rd_addr == 5'd1 &&
            mem_wb_reg_src == 2'b10 && mem_wb_reg_write == 1'b1) begin
            $display("PASS: PC+4 writeback correct");
            pass_count++;
        end else begin
            $display("FAIL: PC+4 writeback mismatch");
            fail_count++;
        end

        // Test 4: No writeback (store instruction)
        $display("\n--- Test 4: No writeback (store) ---");
        ex_mem_alu_result = 32'h0000_4000;
        mem_data_mem = 32'h0;
        ex_mem_rd_addr = 5'd0;
        ex_mem_reg_write = 1'b0;  // No write
        ex_mem_reg_src = 2'b00;
        @(posedge clk);
        #1;
        if (mem_wb_reg_write == 1'b0) begin
            $display("PASS: No writeback for store");
            pass_count++;
        end else begin
            $display("FAIL: Should not write back");
            fail_count++;
        end

        // Test 5: Valid signal propagation
        $display("\n--- Test 5: Valid signal propagation ---");
        ex_mem_valid = 1'b0;
        ex_mem_reg_write = 1'b1;
        @(posedge clk);
        #1;
        if (mem_wb_valid == 1'b0) begin
            $display("PASS: Valid=0 propagated");
            pass_count++;
        end else begin
            $display("FAIL: Valid should be 0");
            fail_count++;
        end

        // Test 6: Load byte sign extension (simulated)
        $display("\n--- Test 6: Load byte data transfer ---");
        ex_mem_valid = 1'b1;
        mem_data_mem = 32'hFFFF_FFFF;  // Sign-extended byte
        ex_mem_rd_addr = 5'd7;
        ex_mem_reg_write = 1'b1;
        ex_mem_reg_src = 2'b01;  // Memory data
        @(posedge clk);
        #1;
        if (mem_wb_mem_data == 32'hFFFF_FFFF) begin
            $display("PASS: Load byte data transferred");
            pass_count++;
        end else begin
            $display("FAIL: Data mismatch");
            fail_count++;
        end

        // Test 7: Load half unsigned (simulated)
        $display("\n--- Test 7: Load half unsigned data ---");
        mem_data_mem = 32'h0000_FFFF;  // Zero-extended half
        ex_mem_rd_addr = 5'd8;
        @(posedge clk);
        #1;
        if (mem_wb_mem_data == 32'h0000_FFFF) begin
            $display("PASS: Load half unsigned data transferred");
            pass_count++;
        end else begin
            $display("FAIL: Data mismatch");
            fail_count++;
        end

        // Test 8: Multiple consecutive transfers
        $display("\n--- Test 8: Multiple consecutive transfers ---");
        for (int i = 0; i < 5; i++) begin
            ex_mem_alu_result = 32'h1000 + (i * 8);
            ex_mem_rd_addr = 5'd10 + i;
            ex_mem_reg_src = 2'b00;  // ALU result
            @(posedge clk);
            #1;
            if (mem_wb_alu_result != (32'h1000 + (i * 8))) begin
                $display("FAIL: Transfer %0d failed", i);
                fail_count++;
                break;
            end
            if (i == 4) begin
                $display("PASS: All consecutive transfers succeeded");
                pass_count++;
            end
        end

        // Test 9: All register sources
        $display("\n--- Test 9: Register source selection ---");
        ex_mem_alu_result = 32'h1111_1111;
        mem_data_mem = 32'h2222_2222;
        id_ex_pc_plus_4 = 32'h3333_3333;
        ex_mem_reg_src = 2'b11;  // Reserved/unused
        ex_mem_rd_addr = 5'd15;
        ex_mem_reg_write = 1'b1;
        @(posedge clk);
        #1;
        if (mem_wb_reg_src == 2'b11) begin
            $display("PASS: Reg source propagated correctly");
            pass_count++;
        end else begin
            $display("FAIL: Reg source mismatch");
            fail_count++;
        end

        // Test 10: Reset clears pipeline
        $display("\n--- Test 10: Reset behavior ---");
        rst_n = 0;
        @(posedge clk);
        #1;
        if (mem_wb_alu_result == 32'h0 && mem_wb_mem_data == 32'h0 &&
            mem_wb_rd_addr == 5'h0 && mem_wb_reg_write == 1'b0 && mem_wb_valid == 1'b0) begin
            $display("PASS: Reset cleared pipeline register");
            pass_count++;
        end else begin
            $display("FAIL: Reset did not clear properly");
            fail_count++;
        end

        #50;

        $display("\n=== All MEM/WB Pipeline Register Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
