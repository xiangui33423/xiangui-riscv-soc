// ============================================================================
// Extended RISC-V 32I CPU Integration Test
// ============================================================================
// Tests comprehensive instruction coverage and hazard scenarios

module tb_riscv32i_cpu_extended;

    logic        clk;
    logic        rst_n;

    // Instruction memory interface
    logic [31:0] i_axi_araddr;
    logic [2:0]  i_axi_arprot;
    logic        i_axi_arvalid;
    logic        i_axi_arready;
    logic [31:0] i_axi_rdata;
    logic [1:0]  i_axi_rresp;
    logic        i_axi_rvalid;
    logic        i_axi_rready;

    // Data memory interface
    logic [31:0] d_axi_araddr;
    logic [2:0]  d_axi_arprot;
    logic        d_axi_arvalid;
    logic        d_axi_arready;
    logic [31:0] d_axi_rdata;
    logic [1:0]  d_axi_rresp;
    logic        d_axi_rvalid;
    logic        d_axi_rready;
    logic [31:0] d_axi_awaddr;
    logic [2:0]  d_axi_awprot;
    logic        d_axi_awvalid;
    logic        d_axi_awready;
    logic [31:0] d_axi_wdata;
    logic [3:0]  d_axi_wstrb;
    logic        d_axi_wvalid;
    logic        d_axi_wready;
    logic [1:0]  d_axi_bresp;
    logic        d_axi_bvalid;
    logic        d_axi_bready;

    // Exception signals
    logic        inst_addr_misaligned;
    logic        illegal_inst;
    logic        load_addr_misaligned;
    logic        store_addr_misaligned;
    logic        ecall_exception;
    logic        ebreak_exception;

    // Debug signals
    logic [31:0] debug_pc;
    logic [31:0] debug_inst;

    int pass_count = 0;
    int fail_count = 0;

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Instantiate CPU
    riscv32i_cpu #(
        .RESET_VECTOR(32'h0000_0000)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .i_axi_araddr(i_axi_araddr),
        .i_axi_arprot(i_axi_arprot),
        .i_axi_arvalid(i_axi_arvalid),
        .i_axi_arready(i_axi_arready),
        .i_axi_rdata(i_axi_rdata),
        .i_axi_rresp(i_axi_rresp),
        .i_axi_rvalid(i_axi_rvalid),
        .i_axi_rready(i_axi_rready),
        .d_axi_araddr(d_axi_araddr),
        .d_axi_arprot(d_axi_arprot),
        .d_axi_arvalid(d_axi_arvalid),
        .d_axi_arready(d_axi_arready),
        .d_axi_rdata(d_axi_rdata),
        .d_axi_rresp(d_axi_rresp),
        .d_axi_rvalid(d_axi_rvalid),
        .d_axi_rready(d_axi_rready),
        .d_axi_awaddr(d_axi_awaddr),
        .d_axi_awprot(d_axi_awprot),
        .d_axi_awvalid(d_axi_awvalid),
        .d_axi_awready(d_axi_awready),
        .d_axi_wdata(d_axi_wdata),
        .d_axi_wstrb(d_axi_wstrb),
        .d_axi_wvalid(d_axi_wvalid),
        .d_axi_wready(d_axi_wready),
        .d_axi_bresp(d_axi_bresp),
        .d_axi_bvalid(d_axi_bvalid),
        .d_axi_bready(d_axi_bready),
        .inst_addr_misaligned(inst_addr_misaligned),
        .illegal_inst(illegal_inst),
        .load_addr_misaligned(load_addr_misaligned),
        .store_addr_misaligned(store_addr_misaligned),
        .ecall_exception(ecall_exception),
        .ebreak_exception(ebreak_exception),
        .debug_pc(debug_pc),
        .debug_inst(debug_inst)
    );

    // Instantiate instruction memory
    axi_memory #(
        .MEM_SIZE(2048)
    ) imem (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr(i_axi_araddr),
        .axi_arprot(i_axi_arprot),
        .axi_arvalid(i_axi_arvalid),
        .axi_arready(i_axi_arready),
        .axi_rdata(i_axi_rdata),
        .axi_rresp(i_axi_rresp),
        .axi_rvalid(i_axi_rvalid),
        .axi_rready(i_axi_rready),
        .axi_awaddr(32'h0),
        .axi_awprot(3'b0),
        .axi_awvalid(1'b0),
        .axi_awready(),
        .axi_wdata(32'h0),
        .axi_wstrb(4'h0),
        .axi_wvalid(1'b0),
        .axi_wready(),
        .axi_bresp(),
        .axi_bvalid(),
        .axi_bready(1'b1)
    );

    // Instantiate data memory
    axi_memory #(
        .MEM_SIZE(2048)
    ) dmem (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr(d_axi_araddr),
        .axi_arprot(d_axi_arprot),
        .axi_arvalid(d_axi_arvalid),
        .axi_arready(d_axi_arready),
        .axi_rdata(d_axi_rdata),
        .axi_rresp(d_axi_rresp),
        .axi_rvalid(d_axi_rvalid),
        .axi_rready(d_axi_rready),
        .axi_awaddr(d_axi_awaddr),
        .axi_awprot(d_axi_awprot),
        .axi_awvalid(d_axi_awvalid),
        .axi_awready(d_axi_awready),
        .axi_wdata(d_axi_wdata),
        .axi_wstrb(d_axi_wstrb),
        .axi_wvalid(d_axi_wvalid),
        .axi_wready(d_axi_wready),
        .axi_bresp(d_axi_bresp),
        .axi_bvalid(d_axi_bvalid),
        .axi_bready(d_axi_bready)
    );

    // Test program
    initial begin
        $display("=== RISC-V 32I CPU Extended Integration Test ===\n");

        // Initialize all memory to NOP
        for (int i = 0; i < 2048; i++) begin
            imem.mem[i] = 32'h00000013;  // NOP (ADDI x0, x0, 0)
        end

        // Reset
        rst_n = 0;
        #20;
        rst_n = 1;
        #10;

        // Test 1: Arithmetic Instructions
        $display("--- Test 1: Arithmetic Instructions ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h00500093;  // ADDI x1, x0, 5
        imem.mem[1]  = 32'h00300113;  // ADDI x2, x0, 3
        imem.mem[2]  = 32'h002081B3;  // ADD  x3, x1, x2    // x3 = 8
        imem.mem[3]  = 32'h40208233;  // SUB  x4, x1, x2    // x4 = 2
        imem.mem[4]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'd8 && dut.u_register_file.regs[4] == 32'd2) begin
            $display("PASS: x3=%0d, x4=%0d", dut.u_register_file.regs[3], dut.u_register_file.regs[4]);
            pass_count++;
        end else begin
            $display("FAIL: x3=%0d (expected 8), x4=%0d (expected 2)",
                    dut.u_register_file.regs[3], dut.u_register_file.regs[4]);
            fail_count++;
        end

        // Test 2: Logical Instructions
        $display("\n--- Test 2: Logical Instructions ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h0FF00093;  // ADDI x1, x0, 255
        imem.mem[1]  = 32'h0F000113;  // ADDI x2, x0, 240
        imem.mem[2]  = 32'h0020F1B3;  // AND  x3, x1, x2    // x3 = 240
        imem.mem[3]  = 32'h0020E233;  // OR   x4, x1, x2    // x4 = 255
        imem.mem[4]  = 32'h0020C2B3;  // XOR  x5, x1, x2    // x5 = 15
        imem.mem[5]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'd240 &&
            dut.u_register_file.regs[4] == 32'd255 &&
            dut.u_register_file.regs[5] == 32'd15) begin
            $display("PASS: AND=%0d, OR=%0d, XOR=%0d",
                    dut.u_register_file.regs[3], dut.u_register_file.regs[4], dut.u_register_file.regs[5]);
            pass_count++;
        end else begin
            $display("FAIL: Got AND=%0d, OR=%0d, XOR=%0d",
                    dut.u_register_file.regs[3], dut.u_register_file.regs[4], dut.u_register_file.regs[5]);
            fail_count++;
        end

        // Test 3: Shift Instructions
        $display("\n--- Test 3: Shift Instructions ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h00800093;  // ADDI x1, x0, 8
        imem.mem[1]  = 32'h00200113;  // ADDI x2, x0, 2
        imem.mem[2]  = 32'h002091B3;  // SLL  x3, x1, x2    // x3 = 32
        imem.mem[3]  = 32'h0020D233;  // SRL  x4, x1, x2    // x4 = 2
        imem.mem[4]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'd32 && dut.u_register_file.regs[4] == 32'd2) begin
            $display("PASS: SLL=%0d, SRL=%0d", dut.u_register_file.regs[3], dut.u_register_file.regs[4]);
            pass_count++;
        end else begin
            $display("FAIL: SLL=%0d (expected 32), SRL=%0d (expected 2)",
                    dut.u_register_file.regs[3], dut.u_register_file.regs[4]);
            fail_count++;
        end

        // Test 4: Load/Store Instructions
        $display("\n--- Test 4: Load/Store Instructions ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h12345137;  // LUI  x2, 0x12345
        imem.mem[1]  = 32'h67810113;  // ADDI x2, x2, 0x678
        imem.mem[2]  = 32'h00000093;  // ADDI x1, x0, 0     // x1 = address 0
        imem.mem[3]  = 32'h0020A023;  // SW   x2, 0(x1)     // Store to addr 0
        imem.mem[4]  = 32'h0000A183;  // LW   x3, 0(x1)     // Load from addr 0
        imem.mem[5]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'h12345678) begin
            $display("PASS: Load/Store x3=0x%h", dut.u_register_file.regs[3]);
            pass_count++;
        end else begin
            $display("FAIL: x3=0x%h (expected 0x12345678)", dut.u_register_file.regs[3]);
            fail_count++;
        end

        // Test 5: Branch Instructions
        $display("\n--- Test 5: Branch Instructions ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h00500093;  // ADDI x1, x0, 5
        imem.mem[1]  = 32'h00500113;  // ADDI x2, x0, 5
        imem.mem[2]  = 32'h00208463;  // BEQ  x1, x2, 8     // Should branch
        imem.mem[3]  = 32'h00100193;  // ADDI x3, x0, 1     // Skipped
        imem.mem[4]  = 32'h00200193;  // ADDI x3, x0, 2     // Executed
        imem.mem[5]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'd2) begin
            $display("PASS: Branch taken correctly, x3=%0d", dut.u_register_file.regs[3]);
            pass_count++;
        end else begin
            $display("FAIL: x3=%0d (expected 2)", dut.u_register_file.regs[3]);
            fail_count++;
        end

        // Test 6: Data Hazard with Forwarding
        $display("\n--- Test 6: Data Hazard with Forwarding ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h00A00093;  // ADDI x1, x0, 10
        imem.mem[1]  = 32'h001081B3;  // ADD  x3, x1, x1    // Uses x1 immediately
        imem.mem[2]  = 32'h003182B3;  // ADD  x5, x3, x3    // Uses x3 immediately
        imem.mem[3]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'd20 && dut.u_register_file.regs[5] == 32'd40) begin
            $display("PASS: Forwarding works, x3=%0d, x5=%0d",
                    dut.u_register_file.regs[3], dut.u_register_file.regs[5]);
            pass_count++;
        end else begin
            $display("FAIL: x3=%0d (expected 20), x5=%0d (expected 40)",
                    dut.u_register_file.regs[3], dut.u_register_file.regs[5]);
            fail_count++;
        end

        // Test 7: Load-Use Hazard
        $display("\n--- Test 7: Load-Use Hazard ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        dmem.mem[0] = 32'd100;
        imem.mem[0]  = 32'h00000093;  // ADDI x1, x0, 0
        imem.mem[1]  = 32'h0000A103;  // LW   x2, 0(x1)     // Load from mem
        imem.mem[2]  = 32'h002101B3;  // ADD  x3, x2, x2    // Use x2 immediately (stall)
        imem.mem[3]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[3] == 32'd200) begin
            $display("PASS: Load-use hazard handled, x3=%0d", dut.u_register_file.regs[3]);
            pass_count++;
        end else begin
            $display("FAIL: x3=%0d (expected 200)", dut.u_register_file.regs[3]);
            fail_count++;
        end

        // Test 8: JAL and JALR
        $display("\n--- Test 8: JAL and JALR ---");
        for (int i = 0; i < 2048; i++) imem.mem[i] = 32'h00000013;
        imem.mem[0]  = 32'h008000EF;  // JAL  x1, 8         // Jump to addr 8, save PC+4 in x1
        imem.mem[1]  = 32'h00100193;  // ADDI x3, x0, 1     // Skipped
        imem.mem[2]  = 32'h00200113;  // ADDI x2, x0, 2     // Executed
        imem.mem[3]  = 32'h00100073;  // EBREAK
        rst_n = 0; #20; rst_n = 1; #10;

        wait(ebreak_exception);
        #20;
        if (dut.u_register_file.regs[1] == 32'd4 && dut.u_register_file.regs[2] == 32'd2) begin
            $display("PASS: JAL works, x1=0x%h, x2=%0d", dut.u_register_file.regs[1], dut.u_register_file.regs[2]);
            pass_count++;
        end else begin
            $display("FAIL: x1=0x%h (expected 0x4), x2=%0d (expected 2)",
                    dut.u_register_file.regs[1], dut.u_register_file.regs[2]);
            fail_count++;
        end

        #100;
        $display("\n=== Extended CPU Integration Tests Completed ===");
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
        #100000;
        $display("\n*** TIMEOUT ***");
        $finish;
    end

endmodule
