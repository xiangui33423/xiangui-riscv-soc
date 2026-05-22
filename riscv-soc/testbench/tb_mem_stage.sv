// ============================================================================
// MEM Stage Testbench
// ============================================================================

import riscv32i_pkg::*;

module tb_mem_stage;

    logic        clk;
    logic        rst_n;
    logic [31:0] ex_mem_alu_result;
    logic [31:0] ex_mem_rs2_data;
    logic        ex_mem_mem_read;
    logic        ex_mem_mem_write;
    logic [2:0]  ex_mem_mem_size;
    logic        ex_mem_mem_unsigned;
    logic        ex_mem_valid;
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
    logic [31:0] mem_data;
    logic        mem_data_valid;
    logic        mem_busy;
    logic        load_addr_misaligned;
    logic        store_addr_misaligned;

    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    mem_stage #(
        .ENABLE_MISALIGN_TRAP(1)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .ex_mem_alu_result(ex_mem_alu_result),
        .ex_mem_rs2_data(ex_mem_rs2_data),
        .ex_mem_mem_read(ex_mem_mem_read),
        .ex_mem_mem_write(ex_mem_mem_write),
        .ex_mem_mem_size(ex_mem_mem_size),
        .ex_mem_mem_unsigned(ex_mem_mem_unsigned),
        .ex_mem_valid(ex_mem_valid),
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
        .mem_data(mem_data),
        .mem_data_valid(mem_data_valid),
        .mem_busy(mem_busy),
        .load_addr_misaligned(load_addr_misaligned),
        .store_addr_misaligned(store_addr_misaligned)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Simple memory model
    logic [31:0] memory [0:255];

    // AXI slave model
    logic [31:0] rd_addr_hold;
    logic [31:0] wr_addr_hold;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            d_axi_arready <= 0;
            d_axi_rdata <= 0;
            d_axi_rresp <= 0;
            d_axi_rvalid <= 0;
            d_axi_awready <= 0;
            d_axi_wready <= 0;
            d_axi_bresp <= 0;
            d_axi_bvalid <= 0;
            rd_addr_hold <= 0;
            wr_addr_hold <= 0;
        end else begin
            // Read address handshake
            if (d_axi_arvalid && !d_axi_arready) begin
                d_axi_arready <= 1;
                rd_addr_hold <= d_axi_araddr;
            end else begin
                d_axi_arready <= 0;
            end

            // Read data response
            if (d_axi_arready) begin
                d_axi_rdata <= memory[rd_addr_hold[9:2]];
                d_axi_rresp <= 2'b00;
                d_axi_rvalid <= 1;
            end else if (d_axi_rvalid && d_axi_rready) begin
                d_axi_rvalid <= 0;
            end

            // Write address handshake
            if (d_axi_awvalid && !d_axi_awready) begin
                d_axi_awready <= 1;
                wr_addr_hold <= d_axi_awaddr;
            end else begin
                d_axi_awready <= 0;
            end

            // Write data handshake
            if (d_axi_wvalid && !d_axi_wready) begin
                d_axi_wready <= 1;
                // Write to memory based on strobe
                if (d_axi_wstrb[0]) memory[wr_addr_hold[9:2]][7:0]   <= d_axi_wdata[7:0];
                if (d_axi_wstrb[1]) memory[wr_addr_hold[9:2]][15:8]  <= d_axi_wdata[15:8];
                if (d_axi_wstrb[2]) memory[wr_addr_hold[9:2]][23:16] <= d_axi_wdata[23:16];
                if (d_axi_wstrb[3]) memory[wr_addr_hold[9:2]][31:24] <= d_axi_wdata[31:24];
            end else begin
                d_axi_wready <= 0;
            end

            // Write response
            if (d_axi_wready) begin
                d_axi_bresp <= 2'b00;
                d_axi_bvalid <= 1;
            end else if (d_axi_bvalid && d_axi_bready) begin
                d_axi_bvalid <= 0;
            end
        end
    end

    // Test sequence
    initial begin
        $display("=== MEM Stage Test Start ===");

        // Initialize
        rst_n = 0;
        ex_mem_alu_result = 0;
        ex_mem_rs2_data = 0;
        ex_mem_mem_read = 0;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_WORD;
        ex_mem_mem_unsigned = 0;
        ex_mem_valid = 0;

        // Initialize memory
        for (int i = 0; i < 256; i++) begin
            memory[i] = 32'h0;
        end
        memory[0] = 32'hDEADBEEF;
        memory[1] = 32'h12345678;
        memory[2] = 32'hABCD0123;

        #20;
        rst_n = 1;
        @(posedge clk);

        // Test 1: Load word aligned
        $display("\n--- Test 1: Load word (aligned) ---");
        ex_mem_alu_result = 32'h0000_0000;
        ex_mem_mem_read = 1;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_WORD;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        // Wait for completion
        wait (!mem_busy);
        @(posedge clk);
        #1;
        if (mem_data == 32'hDEADBEEF) begin
            $display("PASS: Load word = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xDEADBEEF, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 2: Store word aligned
        $display("\n--- Test 2: Store word (aligned) ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_000C;
        ex_mem_rs2_data = 32'hCAFEBABE;
        ex_mem_mem_read = 0;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_WORD;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[3] == 32'hCAFEBABE) begin
            $display("PASS: Store word successful, mem[3] = 0x%h", memory[3]);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xCAFEBABE, got 0x%h", memory[3]);
            fail_count++;
        end

        // Test 3: Load byte unsigned
        $display("\n--- Test 3: Load byte unsigned ---");
        memory[4] = 32'h87654321;
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0010;  // Byte 0
        ex_mem_mem_read = 1;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_mem_unsigned = 1;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h0000_0021) begin
            $display("PASS: Load byte unsigned = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x00000021, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 4: Load byte signed (negative)
        $display("\n--- Test 4: Load byte signed (negative) ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0013;  // Byte 3
        ex_mem_mem_read = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_mem_unsigned = 0;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'hFFFF_FF87) begin
            $display("PASS: Load byte signed = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFFFFFF87, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 5: Store byte
        $display("\n--- Test 5: Store byte ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0014;
        ex_mem_rs2_data = 32'h0000_00AB;
        ex_mem_mem_read = 0;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[5][7:0] == 8'hAB) begin
            $display("PASS: Store byte successful, byte = 0x%h", memory[5][7:0]);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xAB, got 0x%h", memory[5][7:0]);
            fail_count++;
        end

        // Test 6: Load half-word unsigned
        $display("\n--- Test 6: Load half-word unsigned ---");
        memory[6] = 32'hFFFF1234;
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0018;
        ex_mem_mem_read = 1;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_HALF;
        ex_mem_mem_unsigned = 1;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h0000_1234) begin
            $display("PASS: Load half unsigned = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x00001234, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 7: Load half-word signed
        $display("\n--- Test 7: Load half-word signed ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_001A;  // Upper half
        ex_mem_mem_unsigned = 0;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'hFFFF_FFFF) begin
            $display("PASS: Load half signed = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFFFFFFFF, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 8: Store half-word
        $display("\n--- Test 8: Store half-word ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_001C;
        ex_mem_rs2_data = 32'h0000_5678;
        ex_mem_mem_write = 1;
        ex_mem_mem_read = 0;
        ex_mem_mem_size = MEM_HALF;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[7][15:0] == 16'h5678) begin
            $display("PASS: Store half successful, half = 0x%h", memory[7][15:0]);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x5678, got 0x%h", memory[7][15:0]);
            fail_count++;
        end

        // Test 9: Misaligned word load detection
        $display("\n--- Test 9: Misaligned word load ---");
        ex_mem_alu_result = 32'h0000_0021;  // Not 4-byte aligned
        ex_mem_mem_read = 1;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_WORD;
        ex_mem_valid = 1;
        @(posedge clk);
        #1;
        if (load_addr_misaligned) begin
            $display("PASS: Misaligned load detected");
            pass_count++;
        end else begin
            $display("FAIL: Misaligned load not detected");
            fail_count++;
        end
        ex_mem_valid = 0;
        @(posedge clk);

        // Test 10: Misaligned half-word store detection
        $display("\n--- Test 10: Misaligned half-word store ---");
        ex_mem_alu_result = 32'h0000_0023;  // Not 2-byte aligned
        ex_mem_mem_read = 0;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_HALF;
        ex_mem_valid = 1;
        @(posedge clk);
        #1;
        if (store_addr_misaligned) begin
            $display("PASS: Misaligned store detected");
            pass_count++;
        end else begin
            $display("FAIL: Misaligned store not detected");
            fail_count++;
        end
        ex_mem_valid = 0;
        @(posedge clk);

        // Test 11: Load byte from offset 1
        $display("\n--- Test 11: Load byte from offset 1 ---");
        memory[8] = 32'hDEADBEEF;
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0021;  // Address with offset 1
        ex_mem_mem_read = 1;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_mem_unsigned = 1;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h000000BE) begin  // Byte at offset 1
            $display("PASS: Load byte offset 1 = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xBE, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 12: Load byte from offset 2
        $display("\n--- Test 12: Load byte from offset 2 ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0022;  // Address with offset 2
        ex_mem_mem_read = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_mem_unsigned = 1;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h000000AD) begin  // Byte at offset 2
            $display("PASS: Load byte offset 2 = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xAD, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 13: Load byte from offset 3
        $display("\n--- Test 13: Load byte from offset 3 ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0023;  // Address with offset 3
        ex_mem_mem_read = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_mem_unsigned = 1;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h000000DE) begin  // Byte at offset 3
            $display("PASS: Load byte offset 3 = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xDE, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 14: Load half from offset 2 (upper half)
        $display("\n--- Test 14: Load half from offset 2 ---");
        memory[9] = 32'h12345678;
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0026;  // Address with offset 2
        ex_mem_mem_read = 1;
        ex_mem_mem_size = MEM_HALF;
        ex_mem_mem_unsigned = 1;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h00001234) begin  // Upper half
            $display("PASS: Load half offset 2 = 0x%h", mem_data);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0x1234, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 15: Store byte at offset 1
        $display("\n--- Test 15: Store byte at offset 1 ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0029;  // Offset 1
        ex_mem_rs2_data = 32'h000000CC;
        ex_mem_mem_read = 0;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[10][15:8] == 8'hCC) begin
            $display("PASS: Store byte offset 1, byte = 0x%h", memory[10][15:8]);
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xCC at offset 1, got 0x%h", memory[10][15:8]);
            fail_count++;
        end

        // Test 16: Store byte at offset 2
        $display("\n--- Test 16: Store byte at offset 2 ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_002A;  // Offset 2
        ex_mem_rs2_data = 32'h000000DD;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[10][23:16] == 8'hDD) begin
            $display("PASS: Store byte offset 2");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xDD at offset 2");
            fail_count++;
        end

        // Test 17: Store byte at offset 3
        $display("\n--- Test 17: Store byte at offset 3 ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_002B;  // Offset 3
        ex_mem_rs2_data = 32'h000000EE;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_BYTE;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[10][31:24] == 8'hEE) begin
            $display("PASS: Store byte offset 3");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xEE at offset 3");
            fail_count++;
        end

        // Test 18: Store half at offset 2
        $display("\n--- Test 18: Store half at offset 2 ---");
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_002E;  // Offset 2
        ex_mem_rs2_data = 32'h0000ABCD;
        ex_mem_mem_write = 1;
        ex_mem_mem_size = MEM_HALF;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (memory[11][31:16] == 16'hABCD) begin
            $display("PASS: Store half offset 2");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xABCD at offset 2, got 0x%h", memory[11][31:16]);
            fail_count++;
        end

        // Test 19: Load all zeros
        $display("\n--- Test 19: Load all zeros ---");
        memory[12] = 32'h00000000;
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0030;
        ex_mem_mem_read = 1;
        ex_mem_mem_write = 0;
        ex_mem_mem_size = MEM_WORD;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'h0) begin
            $display("PASS: Load all zeros");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0, got 0x%h", mem_data);
            fail_count++;
        end

        // Test 20: Load all ones
        $display("\n--- Test 20: Load all ones ---");
        memory[13] = 32'hFFFFFFFF;
        @(posedge clk);
        ex_mem_alu_result = 32'h0000_0034;
        ex_mem_mem_read = 1;
        ex_mem_mem_size = MEM_WORD;
        ex_mem_valid = 1;
        @(posedge clk);
        ex_mem_valid = 0;

        wait (!mem_busy);
        repeat(5) @(posedge clk);
        #1;
        if (mem_data == 32'hFFFFFFFF) begin
            $display("PASS: Load all ones");
            pass_count++;
        end else begin
            $display("FAIL: Expected 0xFFFFFFFF, got 0x%h", mem_data);
            fail_count++;
        end

        #50;

        $display("\n=== All MEM Stage Tests Completed ===");
        $display("PASSED: %0d / %0d", pass_count, pass_count + fail_count);
        $display("FAILED: %0d / %0d", fail_count, pass_count + fail_count);

        if (fail_count == 0)
            $display("\n*** ALL TESTS PASSED ***");
        else
            $display("\n*** SOME TESTS FAILED ***");

        $finish;
    end

endmodule
