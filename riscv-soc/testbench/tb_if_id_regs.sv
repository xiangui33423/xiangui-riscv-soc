// ============================================================================
// IF/ID Pipeline Register Testbench
// ============================================================================

module tb_if_id_regs;

    logic        clk;
    logic        rst_n;
    logic        stall_id;
    logic        flush_if;
    logic [31:0] pc_if;
    logic [31:0] pc_plus_4_if;
    logic [31:0] instruction_if;
    logic        if_valid;
    logic [31:0] if_id_pc;
    logic [31:0] if_id_pc_plus_4;
    logic [31:0] if_id_inst;
    logic        if_id_valid;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    if_id_regs dut (
        .clk(clk),
        .rst_n(rst_n),
        .stall_id(stall_id),
        .flush_if(flush_if),
        .pc_if(pc_if),
        .pc_plus_4_if(pc_plus_4_if),
        .instruction_if(instruction_if),
        .if_valid(if_valid),
        .if_id_pc(if_id_pc),
        .if_id_pc_plus_4(if_id_pc_plus_4),
        .if_id_inst(if_id_inst),
        .if_id_valid(if_id_valid)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test sequence
    initial begin
        $display("=== IF/ID Pipeline Register Test Start ===");

        // Initialize
        rst_n = 0;
        stall_id = 0;
        flush_if = 0;
        pc_if = 0;
        pc_plus_4_if = 0;
        instruction_if = 0;
        if_valid = 0;
        #20;
        rst_n = 1;
        @(posedge clk);

        // Test 1: Basic data transfer
        $display("\n--- Test 1: Basic data transfer ---");
        pc_if = 32'h0000_1000;
        pc_plus_4_if = 32'h0000_1004;
        instruction_if = 32'h00100093;  // ADDI x1, x0, 1
        if_valid = 1'b1;
        @(posedge clk);
        #1;
        if (if_id_pc == 32'h0000_1000 && if_id_pc_plus_4 == 32'h0000_1004 &&
            if_id_inst == 32'h00100093 && if_id_valid == 1'b1) begin
            $display("PASS: Data transferred correctly");
            pass_count++;
        end else begin
            $display("FAIL: if_id_pc=0x%h, if_id_inst=0x%h, if_id_valid=%b", if_id_pc, if_id_inst, if_id_valid);
            fail_count++;
        end

        // Test 2: Pipeline advance
        $display("\n--- Test 2: Pipeline advance ---");
        pc_if = 32'h0000_1004;
        pc_plus_4_if = 32'h0000_1008;
        instruction_if = 32'h00200113;  // ADDI x2, x0, 2
        @(posedge clk);
        #1;
        if (if_id_pc == 32'h0000_1004 && if_id_inst == 32'h00200113) begin
            $display("PASS: Pipeline advanced");
            pass_count++;
        end else begin
            $display("FAIL: Pipeline did not advance correctly");
            fail_count++;
        end

        // Test 3: Stall - data should not change
        $display("\n--- Test 3: Stall behavior ---");
        stall_id = 1'b1;
        pc_if = 32'h0000_1008;
        pc_plus_4_if = 32'h0000_100C;
        instruction_if = 32'h00300193;  // ADDI x3, x0, 3
        @(posedge clk);
        #1;
        if (if_id_pc == 32'h0000_1004 && if_id_inst == 32'h00200113) begin
            $display("PASS: Data held during stall");
            pass_count++;
        end else begin
            $display("FAIL: Data changed during stall, if_id_pc=0x%h", if_id_pc);
            fail_count++;
        end

        // Test 4: Release stall
        $display("\n--- Test 4: Release stall ---");
        stall_id = 1'b0;
        @(posedge clk);
        #1;
        if (if_id_pc == 32'h0000_1008 && if_id_inst == 32'h00300193) begin
            $display("PASS: Data updated after stall release");
            pass_count++;
        end else begin
            $display("FAIL: Data not updated correctly");
            fail_count++;
        end

        // Test 5: Flush - insert NOP
        $display("\n--- Test 5: Flush inserts NOP ---");
        flush_if = 1'b1;
        pc_if = 32'h0000_100C;
        instruction_if = 32'h00400213;
        @(posedge clk);
        #1;
        if (if_id_inst == 32'h0000_0013 && if_id_valid == 1'b0) begin  // NOP
            $display("PASS: Flush inserted NOP");
            pass_count++;
        end else begin
            $display("FAIL: if_id_inst=0x%h (expected NOP), if_id_valid=%b", if_id_inst, if_id_valid);
            fail_count++;
        end

        // Test 6: Normal operation after flush
        $display("\n--- Test 6: Resume after flush ---");
        flush_if = 1'b0;
        pc_if = 32'h0000_2000;
        pc_plus_4_if = 32'h0000_2004;
        instruction_if = 32'h00500293;
        if_valid = 1'b1;
        @(posedge clk);
        #1;
        if (if_id_pc == 32'h0000_2000 && if_id_inst == 32'h00500293 && if_id_valid == 1'b1) begin
            $display("PASS: Normal operation resumed");
            pass_count++;
        end else begin
            $display("FAIL: if_id_pc=0x%h, if_id_inst=0x%h", if_id_pc, if_id_inst);
            fail_count++;
        end

        // Test 7: Valid signal propagation
        $display("\n--- Test 7: Valid signal propagation ---");
        if_valid = 1'b0;
        pc_if = 32'h0000_2004;
        instruction_if = 32'h00600313;
        @(posedge clk);
        #1;
        if (if_id_valid == 1'b0) begin
            $display("PASS: Valid=0 propagated");
            pass_count++;
        end else begin
            $display("FAIL: if_id_valid should be 0");
            fail_count++;
        end

        // Test 8: Reset clears pipeline
        $display("\n--- Test 8: Reset behavior ---");
        rst_n = 0;
        @(posedge clk);
        #1;
        if (if_id_pc == 32'h0 && if_id_inst == 32'h0000_0013 && if_id_valid == 1'b0) begin
            $display("PASS: Reset cleared pipeline register");
            pass_count++;
        end else begin
            $display("FAIL: Reset did not clear properly");
            fail_count++;
        end

        // Test 9: Multiple consecutive values
        $display("\n--- Test 9: Multiple consecutive transfers ---");
        rst_n = 1;
        @(posedge clk);
        for (int i = 0; i < 5; i++) begin
            pc_if = 32'h1000 + (i * 4);
            pc_plus_4_if = 32'h1004 + (i * 4);
            instruction_if = 32'h00100093 + i;
            if_valid = 1'b1;
            @(posedge clk);
            #1;
            if (if_id_pc != (32'h1000 + (i * 4))) begin
                $display("FAIL: Transfer %0d failed", i);
                fail_count++;
                break;
            end
            if (i == 4) begin
                $display("PASS: All consecutive transfers succeeded");
                pass_count++;
            end
        end

        // Test 10: Stall during flush (flush has priority)
        $display("\n--- Test 10: Flush priority over stall ---");
        stall_id = 1'b1;
        flush_if = 1'b1;
        pc_if = 32'h3000;
        instruction_if = 32'hDEADBEEF;
        @(posedge clk);
        #1;
        if (if_id_inst == 32'h0000_0013 && if_id_valid == 1'b0) begin
            $display("PASS: Flush has priority, NOP inserted");
            pass_count++;
        end else begin
            $display("FAIL: if_id_inst=0x%h (expected NOP)", if_id_inst);
            fail_count++;
        end
        stall_id = 1'b0;
        flush_if = 1'b0;

        #50;

        $display("\n=== All IF/ID Pipeline Register Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
