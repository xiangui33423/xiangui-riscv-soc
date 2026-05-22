// ============================================================================
// IF Stage Testbench - Simplified with correct pipeline understanding
// ============================================================================

module tb_if_stage;

    logic        clk;
    logic        rst_n;
    logic        stall_if;
    logic        flush_if;
    logic        branch_taken;
    logic [31:0] branch_target;
    logic        jump;
    logic [31:0] jump_target;
    logic [31:0] i_axi_araddr;
    logic [2:0]  i_axi_arprot;
    logic        i_axi_arvalid;
    logic        i_axi_arready;
    logic [31:0] i_axi_rdata;
    logic [1:0]  i_axi_rresp;
    logic        i_axi_rvalid;
    logic        i_axi_rready;
    logic [31:0] pc_if;
    logic [31:0] pc_plus_4_if;
    logic [31:0] instruction_if;
    logic        if_valid;
    logic        inst_addr_misaligned;

    // Test variables
    logic [31:0] stall_inst, stall_pc;
    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    if_stage #(
        .RESET_VECTOR(32'h0000_0000)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .stall_if(stall_if),
        .flush_if(flush_if),
        .branch_taken(branch_taken),
        .branch_target(branch_target),
        .jump(jump),
        .jump_target(jump_target),
        .i_axi_araddr(i_axi_araddr),
        .i_axi_arprot(i_axi_arprot),
        .i_axi_arvalid(i_axi_arvalid),
        .i_axi_arready(i_axi_arready),
        .i_axi_rdata(i_axi_rdata),
        .i_axi_rresp(i_axi_rresp),
        .i_axi_rvalid(i_axi_rvalid),
        .i_axi_rready(i_axi_rready),
        .pc_if(pc_if),
        .pc_plus_4_if(pc_plus_4_if),
        .instruction_if(instruction_if),
        .if_valid(if_valid),
        .inst_addr_misaligned(inst_addr_misaligned)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Simple instruction memory model
    logic [31:0] imem [0:255];

    initial begin
        // Initialize instruction memory
        for (int i = 0; i < 256; i++) begin
            imem[i] = 32'h0000_0013;  // NOP
        end

        // Load some test instructions
        imem[0]  = 32'h00100093;  // ADDI x1, x0, 1
        imem[1]  = 32'h00200113;  // ADDI x2, x0, 2
        imem[2]  = 32'h002081B3;  // ADD x3, x1, x2
        imem[8]  = 32'h00500293;  // ADDI x5, x0, 5 (jump target @ 0x20)
    end

    // AXI memory interface simulation
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            i_axi_arready <= 1'b0;
            i_axi_rvalid <= 1'b0;
            i_axi_rdata <= 32'h0;
            i_axi_rresp <= 2'b00;
        end else begin
            // Address channel handshake
            if (i_axi_arvalid && !i_axi_arready) begin
                i_axi_arready <= 1'b1;
            end else begin
                i_axi_arready <= 1'b0;
            end

            // Data channel response
            if (i_axi_arready && i_axi_arvalid) begin
                i_axi_rvalid <= 1'b1;
                i_axi_rdata <= imem[i_axi_araddr[9:2]];
                i_axi_rresp <= 2'b00;  // OKAY
            end else if (i_axi_rvalid && i_axi_rready) begin
                i_axi_rvalid <= 1'b0;
            end
        end
    end

    // Helper task to wait for a specific instruction
    task wait_for_instruction(input logic [31:0] expected_inst);
        int timeout = 0;
        while (timeout < 20) begin
            @(posedge clk);
            #1;
            if (if_valid && instruction_if == expected_inst) begin
                return;
            end
            timeout++;
        end
        $display("TIMEOUT waiting for instruction 0x%h", expected_inst);
    endtask

    // Test sequence
    initial begin
        $display("=== IF Stage Test Start ===");

        // Initialize
        rst_n = 0;
        stall_if = 0;
        flush_if = 0;
        branch_taken = 0;
        branch_target = 0;
        jump = 0;
        jump_target = 0;

        // Reset
        #20;
        rst_n = 1;
        @(posedge clk);

        // Test 1: Sequential fetch - just check we get the right instructions in order
        $display("\n--- Test 1: Sequential instruction fetch ---");

        wait_for_instruction(32'h00100093);
        if (if_valid && instruction_if == 32'h00100093) begin
            $display("PASS: Got instruction 0x00100093");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x00100093, got 0x%h", instruction_if);
            fail_count++;
        end

        wait_for_instruction(32'h00200113);
        if (if_valid && instruction_if == 32'h00200113) begin
            $display("PASS: Got instruction 0x00200113");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x00200113, got 0x%h", instruction_if);
            fail_count++;
        end

        wait_for_instruction(32'h002081B3);
        if (if_valid && instruction_if == 32'h002081B3) begin
            $display("PASS: Got instruction 0x002081B3");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x002081B3, got 0x%h", instruction_if);
            fail_count++;
        end

        // Test 2: Jump
        $display("\n--- Test 2: Jump to address 0x20 ---");
        @(posedge clk);
        #1;
        jump = 1;
        jump_target = 32'h0000_0020;
        @(posedge clk);
        #1;
        jump = 0;

        // Wait for jump target instruction
        wait_for_instruction(32'h00500293);
        if (if_valid && instruction_if == 32'h00500293) begin
            $display("PASS: Jump successful, got inst 0x%h at PC 0x%h", instruction_if, pc_if);
            pass_count++;
        end else begin
            $display("FAIL: Expected inst 0x00500293, got 0x%h at 0x%h",
                     instruction_if, pc_if);
            fail_count++;
        end

        // Test 3: Stall
        $display("\n--- Test 3: Pipeline stall ---");

        @(posedge clk);
        @(posedge clk);
        #1;
        stall_inst = instruction_if;
        stall_pc = pc_if;

        stall_if = 1;
        repeat(3) @(posedge clk);
        #1;

        if (instruction_if == stall_inst && pc_if == stall_pc) begin
            $display("PASS: Outputs stable during stall");
            pass_count++;
        end else begin
            $display("FAIL: Outputs changed during stall");
            fail_count++;
        end
        stall_if = 0;

        // Test 4: Flush
        $display("\n--- Test 4: Pipeline flush ---");
        @(posedge clk);
        #1;
        flush_if = 1;
        @(posedge clk);
        #1;
        flush_if = 0;

        if (!if_valid) begin
            $display("PASS: if_valid cleared after flush");
            pass_count++;
        end else begin
            $display("FAIL: if_valid not cleared");
            fail_count++;
        end

        // Test 5: Misaligned PC
        $display("\n--- Test 5: Misaligned PC detection ---");
        @(posedge clk);
        #1;
        jump = 1;
        jump_target = 32'h0000_0003;  // Misaligned
        @(posedge clk);
        #1;
        jump = 0;
        @(posedge clk);
        #1;

        if (inst_addr_misaligned) begin
            $display("PASS: Misalignment detected");
            pass_count++;
        end else begin
            $display("FAIL: Misalignment not detected");
            fail_count++;
        end

        #50;
        $display("\n=== All IF Stage Tests Completed ===");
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
