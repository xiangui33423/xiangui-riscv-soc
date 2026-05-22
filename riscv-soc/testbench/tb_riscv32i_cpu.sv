// ============================================================================
// RISC-V 32I CPU Top-Level Testbench
// ============================================================================

module tb_riscv32i_cpu #(
    parameter USE_EXTERNAL_CLK = 0,  // Set to 1 for Verilator
    parameter LOAD_FROM_FILE = 0,    // Set to 1 to load from file
    parameter string MEM_FILE = "",  // Memory file path
    parameter CPU_ENABLE_ICACHE = 1,
    parameter CPU_ENABLE_DCACHE = 1,
    parameter CPU_CACHE_SIZE    = 4096,  // bytes per cache
    parameter CPU_CACHE_WAYS    = 1,     // ICache associativity
    parameter CPU_CACHE_LINE    = 32,    // ICache cacheline size in bytes
    parameter CPU_DCACHE_SIZE   = 256,   // DCache size in bytes
    parameter CPU_DCACHE_WAYS   = 2,     // DCache associativity
    parameter CPU_DCACHE_LINE   = 16,    // DCache cacheline size in bytes
    // AXI memory 时序参数（ns），对应 DDR3-1600 CL11，100MHz 系统时钟
    parameter MEM_CLK_PERIOD_NS = 10,   // 时钟周期，100MHz
    parameter MEM_T_CL_NS       = 14,   // CAS Latency
    parameter MEM_T_RCD_NS      = 14,   // RAS-to-CAS Delay
    parameter MEM_T_RP_NS       = 14,   // Row Precharge
    parameter MEM_T_RAS_NS      = 35,   // Min Row Active Time
    parameter MEM_T_WR_NS       = 15,   // Write Recovery
    parameter MEM_T_CTRL_NS     = 30    // 控制器流水线开销
) (
    input  logic ext_clk,   // External clock for Verilator
    input  logic ext_rst_n  // External reset for Verilator (active low)
);

    logic        clk;
    logic        rst_n;

    // Instruction memory interface
    logic [31:0] i_axi_araddr;
    logic [2:0]  i_axi_arprot;
    logic        i_axi_arvalid;
    logic        i_axi_arready;
    logic [127:0] i_axi_rdata;
    logic [1:0]  i_axi_rresp;
    logic        i_axi_rvalid;
    logic        i_axi_rready;

    // Data memory interface
    logic [31:0] d_axi_araddr;
    logic [2:0]  d_axi_arprot;
    logic        d_axi_arvalid;
    logic        d_axi_arready;
    logic [127:0] d_axi_rdata;
    logic [1:0]  d_axi_rresp;
    logic        d_axi_rvalid;
    logic        d_axi_rready;
    logic [31:0] d_axi_awaddr;
    logic [2:0]  d_axi_awprot;
    logic        d_axi_awvalid;
    logic        d_axi_awready;
    logic [127:0] d_axi_wdata;
    logic [15:0]  d_axi_wstrb;
    logic        d_axi_wvalid;
    logic        d_axi_wready;
    logic [1:0]  d_axi_bresp;
    logic        d_axi_bvalid;
    logic        d_axi_bready;

    // Memory, UART and Timer interfaces (after address decode)
    logic [127:0] mem_axi_rdata;
    logic [1:0]  mem_axi_rresp;
    logic        mem_axi_rvalid;
    logic        mem_axi_arready;
    logic        mem_axi_awready;
    logic        mem_axi_wready;
    logic [1:0]  mem_axi_bresp;
    logic        mem_axi_bvalid;

    logic [31:0] uart_axi_rdata;
    logic [1:0]  uart_axi_rresp;
    logic        uart_axi_rvalid;
    logic        uart_axi_arready;
    logic        uart_axi_awready;
    logic        uart_axi_wready;
    logic [1:0]  uart_axi_bresp;
    logic        uart_axi_bvalid;

    logic [31:0] timer_axi_rdata;
    logic [1:0]  timer_axi_rresp;
    logic        timer_axi_rvalid;
    logic        timer_axi_arready;
    logic        timer_axi_awready;
    logic        timer_axi_wready;
    logic [1:0]  timer_axi_bresp;
    logic        timer_axi_bvalid;

    // Address decode signals (keep read/write channels independent)
    logic        sel_uart_read;
    logic        sel_timer_read;
    logic        sel_mem_read;
    logic        sel_uart_write;
    logic        sel_timer_write;
    logic        sel_mem_write;

    // UART base address: 0x60000000, Timer base address: 0x60040000
    assign sel_uart_read = (d_axi_araddr[31:16] == 16'h6000);
    assign sel_timer_read = (d_axi_araddr[31:16] == 16'h6004);
    assign sel_mem_read = !sel_uart_read && !sel_timer_read;

    assign sel_uart_write = (d_axi_awaddr[31:16] == 16'h6000);
    assign sel_timer_write = (d_axi_awaddr[31:16] == 16'h6004);
    assign sel_mem_write = !sel_uart_write && !sel_timer_write;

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
    logic        wb_inst_commit;

    // Performance counter signals from DUT
    logic        perf_icache_stall;
    logic        perf_dcache_stall;
    logic        perf_data_stall;
    logic        perf_ctrl_flush;
    logic        perf_muldiv_stall;
    logic        perf_branch;
    logic        perf_btb_miss;

    // ========================================================================
    // Address decoder - route data bus to memory, UART or Timer
    // ========================================================================

    // Debug: monitor data bus activity
    // Detect hit_good_trap / _halt via ebreak_exception + a0 register value
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
        end else begin
            if (ebreak_exception) begin
                if (dut.u_register_file.regs[10] == 32'h0) begin
                    $display("\n[SIM] *** hit_good_trap: Program completed successfully! ***\n");
                end else begin
                    $display("\n[SIM] *** _halt: Program halted with error code %0d ***\n", dut.u_register_file.regs[10]);
                end
                // Print hardware performance counters
                if (timer_inst.counter > 0) begin
                    longint unsigned inst_cnt64;
                    longint unsigned cyc_cnt64;
                    longint unsigned ipc_frac_2dp;
                    longint unsigned btb_acc;
                    inst_cnt64 = timer_inst.inst_counter;
                    cyc_cnt64 = timer_inst.counter;
                    ipc_frac_2dp = ((inst_cnt64 % cyc_cnt64) * 100) / cyc_cnt64;
                    btb_acc = (timer_inst.branch_cnt > 0) ?
                              (timer_inst.branch_cnt - timer_inst.btb_miss_cnt) * 100 / timer_inst.branch_cnt : 100;
                    $display("[SIM] cycles=%0d insts=%0d IPC=%0d.%02d icache_stall=%0d dcache_stall=%0d data_stall=%0d muldiv_stall=%0d ctrl_flush=%0d btb_branch=%0d btb_miss=%0d btb_acc=%0d%%",
                        timer_inst.counter,
                        timer_inst.inst_counter,
                        timer_inst.inst_counter / timer_inst.counter,
                        ipc_frac_2dp,
                        timer_inst.icache_stall_cnt,
                        timer_inst.dcache_stall_cnt,
                        timer_inst.data_stall_cnt,
                        timer_inst.muldiv_stall_cnt,
                        timer_inst.ctrl_flush_cnt,
                        timer_inst.branch_cnt,
                        timer_inst.btb_miss_cnt,
                        btb_acc);
                end
                $finish;
            end
        end
    end

    // Read response muxing  (UART/Timer are 32-bit; expand to 128-bit)
    always_comb begin
        if (sel_uart_read) begin
            d_axi_rdata   = {96'h0, uart_axi_rdata};
            d_axi_rresp   = uart_axi_rresp;
            d_axi_rvalid  = uart_axi_rvalid;
            d_axi_arready = uart_axi_arready;
        end else if (sel_timer_read) begin
            d_axi_rdata   = {96'h0, timer_axi_rdata};
            d_axi_rresp   = timer_axi_rresp;
            d_axi_rvalid  = timer_axi_rvalid;
            d_axi_arready = timer_axi_arready;
        end else begin
            // Memory reads return 128-bit data
            d_axi_rdata   = mem_axi_rdata;
            d_axi_rresp   = mem_axi_rresp;
            d_axi_rvalid  = mem_axi_rvalid;
            d_axi_arready = mem_axi_arready;
        end
    end

    // Write response muxing
    always_comb begin
        if (sel_uart_write) begin
            d_axi_awready = uart_axi_awready;
            d_axi_wready  = uart_axi_wready;
            d_axi_bresp   = uart_axi_bresp;
            d_axi_bvalid  = uart_axi_bvalid;
        end else if (sel_timer_write) begin
            d_axi_awready = timer_axi_awready;
            d_axi_wready  = timer_axi_wready;
            d_axi_bresp   = timer_axi_bresp;
            d_axi_bvalid  = timer_axi_bvalid;
        end else begin
            // Memory writes go through DCache
            d_axi_awready = mem_axi_awready;
            d_axi_wready  = mem_axi_wready;
            d_axi_bresp   = mem_axi_bresp;
            d_axi_bvalid  = mem_axi_bvalid;
        end
    end

    // ========================================================================
    // Instantiate CPU
    // ========================================================================

    riscv32i_cpu #(
        .RESET_VECTOR(32'h0000_0000),
        .ENABLE_ICACHE(CPU_ENABLE_ICACHE),
        .ENABLE_DCACHE(CPU_ENABLE_DCACHE),
        .ICACHE_SIZE(CPU_CACHE_SIZE),
        .DCACHE_SIZE(CPU_DCACHE_SIZE),
        .CACHE_WAYS(CPU_CACHE_WAYS),
        .CACHE_LINE(CPU_CACHE_LINE),
        .DCACHE_WAYS(CPU_DCACHE_WAYS),
        .DCACHE_LINE(CPU_DCACHE_LINE)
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
        .debug_inst(debug_inst),
        .wb_inst_commit(wb_inst_commit),
        .perf_icache_stall(perf_icache_stall),
        .perf_dcache_stall(perf_dcache_stall),
        .perf_data_stall(perf_data_stall),
        .perf_ctrl_flush(perf_ctrl_flush),
        .perf_muldiv_stall(perf_muldiv_stall),
        .perf_branch(perf_branch),
        .perf_btb_miss(perf_btb_miss)
    );

    // ========================================================================
    // Instantiate instruction memory
    // ========================================================================

    axi_memory #(
        .MEM_SIZE       (262144),           // 1MB (262144 32-bit words)
        .CLK_PERIOD_NS  (MEM_CLK_PERIOD_NS),
        .T_CL_NS        (MEM_T_CL_NS),
        .T_RCD_NS       (MEM_T_RCD_NS),
        .T_RP_NS        (MEM_T_RP_NS),
        .T_RAS_NS       (MEM_T_RAS_NS),
        .T_WR_NS        (MEM_T_WR_NS),
        .T_CTRL_NS      (MEM_T_CTRL_NS)
    ) imem (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr (i_axi_araddr),
        .axi_arprot (i_axi_arprot),
        .axi_arvalid(i_axi_arvalid),
        .axi_arready(i_axi_arready),
        .axi_rdata  (i_axi_rdata),
        .axi_rresp  (i_axi_rresp),
        .axi_rvalid (i_axi_rvalid),
        .axi_rready (i_axi_rready),
        .axi_awaddr(32'h0),
        .axi_awprot(3'b0),
        .axi_awvalid(1'b0),
        .axi_awready(),
        .axi_wdata(128'h0),
        .axi_wstrb(16'h0),
        .axi_wvalid(1'b0),
        .axi_wready(),
        .axi_bresp(),
        .axi_bvalid(),
        .axi_bready(1'b0)
    );

    // ========================================================================
    // Instantiate data memory
    // ========================================================================

    axi_memory #(
        .MEM_SIZE       (16777216),         // 64MB
        .CLK_PERIOD_NS  (MEM_CLK_PERIOD_NS),
        .T_CL_NS        (MEM_T_CL_NS),
        .T_RCD_NS       (MEM_T_RCD_NS),
        .T_RP_NS        (MEM_T_RP_NS),
        .T_RAS_NS       (MEM_T_RAS_NS),
        .T_WR_NS        (MEM_T_WR_NS),
        .T_CTRL_NS      (MEM_T_CTRL_NS)
    ) dmem (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr (d_axi_araddr),
        .axi_arprot (d_axi_arprot),
        .axi_arvalid(sel_mem_read  ? d_axi_arvalid : 1'b0),
        .axi_arready(mem_axi_arready),
        .axi_rdata  (mem_axi_rdata),
        .axi_rresp  (mem_axi_rresp),
        .axi_rvalid (mem_axi_rvalid),
        .axi_rready (d_axi_rready),
        .axi_awaddr (d_axi_awaddr),
        .axi_awprot (d_axi_awprot),
        .axi_awvalid(sel_mem_write ? d_axi_awvalid : 1'b0),
        .axi_awready(mem_axi_awready),
        .axi_wdata  (d_axi_wdata),
        .axi_wstrb  (d_axi_wstrb),
        .axi_wvalid (sel_mem_write ? d_axi_wvalid  : 1'b0),
        .axi_wready (mem_axi_wready),
        .axi_bresp  (mem_axi_bresp),
        .axi_bvalid (mem_axi_bvalid),
        .axi_bready (d_axi_bready)
    );

    // ========================================================================
    // Instantiate UART
    // ========================================================================

    uart_lite uart (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr(d_axi_araddr),
        .axi_arprot(d_axi_arprot),
        .axi_arvalid(sel_uart_read ? d_axi_arvalid : 1'b0),
        .axi_arready(uart_axi_arready),
        .axi_rdata(uart_axi_rdata),
        .axi_rresp(uart_axi_rresp),
        .axi_rvalid(uart_axi_rvalid),
        .axi_rready(d_axi_rready),
        .axi_awaddr(d_axi_awaddr),
        .axi_awprot(d_axi_awprot),
        .axi_awvalid(sel_uart_write ? d_axi_awvalid : 1'b0),
        .axi_awready(uart_axi_awready),
        .axi_wdata(d_axi_wdata),
        .axi_wstrb(d_axi_wstrb),
        .axi_wvalid(sel_uart_write ? d_axi_wvalid : 1'b0),
        .axi_wready(uart_axi_wready),
        .axi_bresp(uart_axi_bresp),
        .axi_bvalid(uart_axi_bvalid),
        .axi_bready(d_axi_bready)
    );

    // ========================================================================
    // Instantiate Timer
    // ========================================================================

    timer timer_inst (
        .clk(clk),
        .rst_n(rst_n),
        .inst_commit(wb_inst_commit),
        .icache_stall(perf_icache_stall),
        .dcache_stall(perf_dcache_stall),
        .data_stall(perf_data_stall),
        .ctrl_flush(perf_ctrl_flush),
        .muldiv_stall(perf_muldiv_stall),
        .branch_event(perf_branch),
        .btb_miss(perf_btb_miss),
        .axi_araddr(d_axi_araddr),
        .axi_arprot(d_axi_arprot),
        .axi_arvalid(sel_timer_read ? d_axi_arvalid : 1'b0),
        .axi_arready(timer_axi_arready),
        .axi_rdata(timer_axi_rdata),
        .axi_rresp(timer_axi_rresp),
        .axi_rvalid(timer_axi_rvalid),
        .axi_rready(d_axi_rready),
        .axi_awaddr(d_axi_awaddr),
        .axi_awprot(d_axi_awprot),
        .axi_awvalid(sel_timer_write ? d_axi_awvalid : 1'b0),
        .axi_awready(timer_axi_awready),
        .axi_wdata(d_axi_wdata),
        .axi_wstrb(d_axi_wstrb),
        .axi_wvalid(sel_timer_write ? d_axi_wvalid : 1'b0),
        .axi_wready(timer_axi_wready),
        .axi_bresp(timer_axi_bresp),
        .axi_bvalid(timer_axi_bvalid),
        .axi_bready(d_axi_bready)
    );

    // ========================================================================
    // Clock generation
    // ========================================================================

    // For Verilator: use external clock; for iverilog: generate internally
    generate
        if (USE_EXTERNAL_CLK) begin : gen_ext_clk
            assign clk = ext_clk;
            assign rst_n = ext_rst_n;
        end else begin : gen_int_clk
            initial begin
                clk = 0;
                forever #5 clk = ~clk;
            end
        end
    endgenerate

    // ========================================================================
    // Test program - Load program into memory
    // ========================================================================

    initial begin
        integer i;
        string runtime_mem_file;

        // For Verilator: Load memory from file
        if (USE_EXTERNAL_CLK) begin
            $display("=== Verilator Mode: External clock and reset ===");
            // First try runtime +mem_file=xxx argument, then fall back to compile-time MEM_FILE
            if ($value$plusargs("mem_file=%s", runtime_mem_file)) begin
                $display("Loading memory from file (runtime): %s", runtime_mem_file);
                $readmemh(runtime_mem_file, imem.mem);
                $readmemh(runtime_mem_file, dmem.mem);
                $display("Memory loaded successfully");
                $display("First 10 instructions in memory:");
                for (i = 0; i < 10; i = i + 1) begin
                    $display("  [%04d] 0x%08x", i, imem.mem[i]);
                end
            end else if (LOAD_FROM_FILE && MEM_FILE != "") begin
                $display("Loading memory from file: %s", MEM_FILE);
                $readmemh(MEM_FILE, imem.mem);
                // Load the same image into dmem so .rodata/.data reads are visible
                // on the data bus in this Harvard testbench setup.
                $readmemh(MEM_FILE, dmem.mem);
                $display("Memory loaded successfully");
                $display("First 10 instructions in memory:");
                for (i = 0; i < 10; i = i + 1) begin
                    $display("  [%04d] 0x%08x", i, imem.mem[i]);
                end
            end else begin
                $display("No memory file specified");
            end
        end
`ifndef VERILATOR
        // For iverilog or other simulators: full simulation control
        else begin
            $display("=== RISC-V 32I CPU Integration Test ===\n");

            // Enable waveform dump
            $dumpfile("dump.vcd");
            $dumpvars(0, tb_riscv32i_cpu);

            // Reset
            rst_n = 0;
            #20;
            rst_n = 1;
            #10;

            // Load test program
            if (LOAD_FROM_FILE && MEM_FILE != "") begin
                $display("Loading program from file: %s", MEM_FILE);
                $readmemh(MEM_FILE, imem.mem);
                $display("Program loaded from file");
            end else begin
                imem.mem[0] = 32'h00100093;  // ADDI x1, x0, 1
                imem.mem[1] = 32'h00200113;  // ADDI x2, x0, 2
                imem.mem[2] = 32'h00300193;  // ADDI x3, x0, 3
                imem.mem[3] = 32'h00400213;  // ADDI x4, x0, 4
                imem.mem[4] = 32'h00500293;  // ADDI x5, x0, 5
                imem.mem[5] = 32'h002081B3;  // ADD  x3, x1, x2
                imem.mem[6] = 32'h004282B3;  // ADD  x5, x5, x4
                imem.mem[7] = 32'h00100073;  // EBREAK
                $display("Built-in test program loaded");
            end

            $display("Starting CPU execution...\n");

            fork
                begin
                    forever begin
                        @(posedge clk);
                        if (debug_inst != 32'h0000_0013) begin
                            $display("PC=0x%h  Inst=0x%h", debug_pc, debug_inst);
                        end
                    end
                end

                begin
                    wait(ebreak_exception);
                    #50;
                    $display("\n=== EBREAK detected, stopping CPU ===");

                    $display("\nFinal register values:");
                    $display("x1 = %d (expected 1)", dut.u_register_file.regs[1]);
                    $display("x2 = %d (expected 2)", dut.u_register_file.regs[2]);
                    $display("x3 = %d (expected 3)", dut.u_register_file.regs[3]);
                    $display("x4 = %d (expected 4)", dut.u_register_file.regs[4]);
                    $display("x5 = %d (expected 9)", dut.u_register_file.regs[5]);

                    assert(dut.u_register_file.regs[1] == 32'd1) else $error("x1 mismatch");
                    assert(dut.u_register_file.regs[2] == 32'd2) else $error("x2 mismatch");
                    assert(dut.u_register_file.regs[3] == 32'd3) else $error("x3 mismatch");
                    assert(dut.u_register_file.regs[4] == 32'd4) else $error("x4 mismatch");
                    assert(dut.u_register_file.regs[5] == 32'd9) else $error("x5 mismatch");

                    $display("\n=== All Integration Tests Passed ===");
                    $finish;
                end
            join_any

            #10000;
            $error("TIMEOUT: CPU did not complete execution");
            $finish;
        end
`endif
    end

endmodule
