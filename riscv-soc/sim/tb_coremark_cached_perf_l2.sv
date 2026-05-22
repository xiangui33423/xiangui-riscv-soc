module tb_coremark_cached_perf_l2;
    localparam int MEM_BYTES  = 2 * 1024 * 1024;
    localparam int MEM_WORDS  = MEM_BYTES / 4;
    localparam int MAX_CYCLES = 30000000;
    localparam [63:0] UART_BASE   = 64'h0000_0000_6000_0000;
    localparam [63:0] TIMER_BASE  = 64'h0000_0000_6004_0000;
    localparam [31:0] HALT_PC     = 32'h000013f8;

    logic clk = 0, rst_n;
    always #5 clk = ~clk;

    logic [63:0]  mem_araddr, mem_awaddr;
    logic [127:0] mem_rdata, mem_wdata;
    logic [15:0]  mem_wstrb;
    logic         mem_arvalid, mem_arready, mem_rvalid, mem_rready;
    logic         mem_awvalid, mem_awready, mem_wvalid, mem_wready, mem_bvalid, mem_bready;
    logic         cache_inv_valid = 1'b0;
    logic [63:0]  cache_inv_addr  = 64'h0;
    logic         cache_inv_ready;

    rv64_superscalar_6stage_cached_perf dut(.*);

    logic [7:0] init_mem [0:MEM_BYTES-1];
    integer i;

    logic        mem_main_arready, mem_main_rvalid, mem_main_awready, mem_main_wready, mem_main_bvalid;
    logic [127:0] mem_main_rdata;
    logic [1:0]  mem_main_rresp, mem_main_bresp;

    logic        mmio_rvalid;
    logic [127:0] mmio_rdata;
    logic        mmio_write_pending;
    logic        mmio_bvalid;
    logic [63:0] mmio_write_addr;

    integer cycle = 0;
    integer uart_count = 0;
    logic [31:0] timer_cycles = 32'h0;
    logic [31:0] timer_insts  = 32'h0;
    integer stall_data_cycles = 0;
    integer stall_mem_cycles = 0;
    integer stall_replay_cycles = 0;
    integer flush_cycles = 0;
    integer dual_issue_cycles = 0;
    integer wb_slot0_commits = 0;
    integer wb_slot1_commits = 0;
    logic        timer_enable = 1'b1;
    logic seen_main = 1'b0;
    logic seen_core_mark = 1'b0;
    logic seen_printf = 1'b0;
    logic seen_good_trap = 1'b0;
    logic seen_bad_trap = 1'b0;
    logic seen_ebreak = 1'b0;
    integer ebreak_drain_cycles = 0;

    function automatic logic is_mmio(input [63:0] addr);
        begin
            is_mmio = (addr[31:24] == 8'h60);
        end
    endfunction

    function automatic [31:0] mmio_read_word(input [63:0] addr);
        begin
            if (addr >= TIMER_BASE && addr < (TIMER_BASE + 64'd16)) begin
                case (addr - TIMER_BASE)
                    64'd0: mmio_read_word = timer_cycles;
                    64'd4: mmio_read_word = timer_insts;
                    64'd8: mmio_read_word = {31'b0, timer_enable};
                    default: mmio_read_word = 32'h0;
                endcase
            end else if (addr == (UART_BASE + 64'h8)) begin
                mmio_read_word = 32'h0;
            end else begin
                mmio_read_word = 32'h0;
            end
        end
    endfunction

    function automatic [127:0] mmio_pack_read(input [63:0] addr, input [31:0] data);
        begin
            mmio_pack_read = (128'(data) << (addr[3:0] * 8));
        end
    endfunction

    function automatic [31:0] mmio_extract_word(input [63:0] addr, input [127:0] data);
        begin
            mmio_extract_word = (data >> (addr[3:0] * 8));
        end
    endfunction

    assign mem_arready = is_mmio(mem_araddr) ? !mmio_rvalid : mem_main_arready;
    assign mem_rvalid  = is_mmio(mem_araddr) ? mmio_rvalid  : mem_main_rvalid;
    assign mem_rdata   = is_mmio(mem_araddr) ? mmio_rdata   : mem_main_rdata;

    assign mem_awready = is_mmio(mem_awaddr) ? !mmio_write_pending : mem_main_awready;
    assign mem_wready  = mmio_write_pending ? 1'b1 : mem_main_wready;
    assign mem_bvalid  = mmio_write_pending ? mmio_bvalid : mem_main_bvalid;

    axi_memory_latency #(
        .MEM_SIZE      (MEM_WORDS),
        .CLK_PERIOD_NS (10),
        .T_CL_NS       (14),
        .T_RCD_NS      (14),
        .T_RP_NS       (14),
        .T_RAS_NS      (35),
        .T_WR_NS       (15),
        .T_CTRL_NS     (30)
    ) main_mem (
        .clk(clk),
        .rst_n(rst_n),
        .axi_araddr (mem_araddr[31:0]),
        .axi_arprot (3'b000),
        .axi_arvalid(mem_arvalid && !is_mmio(mem_araddr)),
        .axi_arready(mem_main_arready),
        .axi_rdata  (mem_main_rdata),
        .axi_rresp  (mem_main_rresp),
        .axi_rvalid (mem_main_rvalid),
        .axi_rready (mem_rready),
        .axi_awaddr (mem_awaddr[31:0]),
        .axi_awprot (3'b000),
        .axi_awvalid(mem_awvalid && !is_mmio(mem_awaddr)),
        .axi_awready(mem_main_awready),
        .axi_wdata  (mem_wdata),
        .axi_wstrb  (mem_wstrb),
        .axi_wvalid (mem_wvalid && !mmio_write_pending),
        .axi_wready (mem_main_wready),
        .axi_bresp  (mem_main_bresp),
        .axi_bvalid (mem_main_bvalid),
        .axi_bready (mem_bready)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mmio_rvalid <= 1'b0;
            mmio_rdata  <= '0;
            mmio_write_pending <= 1'b0;
            mmio_bvalid <= 1'b0;
            mmio_write_addr <= '0;
        end else begin
            if (!mmio_rvalid && mem_arvalid && is_mmio(mem_araddr)) begin
                mmio_rvalid <= 1'b1;
                mmio_rdata  <= mmio_pack_read(mem_araddr, mmio_read_word(mem_araddr));
            end else if (mmio_rvalid && mem_rready) begin
                mmio_rvalid <= 1'b0;
            end

            if (!mmio_write_pending && mem_awvalid && is_mmio(mem_awaddr)) begin
                mmio_write_pending <= 1'b1;
                mmio_write_addr    <= mem_awaddr;
            end

            if (mmio_write_pending && !mmio_bvalid && mem_wvalid) begin
                if (mmio_write_addr == UART_BASE || mmio_write_addr == (UART_BASE + 64'h4)) begin
                    $write("%c", mem_wdata[mmio_write_addr[3:0] * 8 +: 8]);
                    $fflush();
                    uart_count <= uart_count + 1;
                end else if (mmio_write_addr == (TIMER_BASE + 64'h8)) begin
                    timer_enable <= (mmio_extract_word(mmio_write_addr, mem_wdata) == 32'h0);
                end
                mmio_bvalid <= 1'b1;
            end else if (mmio_write_pending && mmio_bvalid && mem_bready) begin
                mmio_bvalid <= 1'b0;
                mmio_write_pending <= 1'b0;
            end
        end
    end

    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1)
            init_mem[i] = 8'h00;
        $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1_fix/sim/coremark.hex", init_mem);
        for (i = 0; i < MEM_WORDS; i = i + 1)
            main_mem.mem[i] = {init_mem[i*4 + 3], init_mem[i*4 + 2], init_mem[i*4 + 1], init_mem[i*4 + 0]};
        $display("Loaded perf+L2 CoreMark image into real-latency unified memory");
    end

    always_ff @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;
            if (timer_enable)
                timer_cycles <= timer_cycles + 32'd1;

            if (dut.u_cpu.stall_for_data)
                stall_data_cycles <= stall_data_cycles + 1;
            if (dut.u_cpu.stall_for_mem)
                stall_mem_cycles <= stall_mem_cycles + 1;
            if (dut.u_cpu.stall_for_replay)
                stall_replay_cycles <= stall_replay_cycles + 1;
            if (dut.u_cpu.flush)
                flush_cycles <= flush_cycles + 1;
            if (dut.u_cpu.issue_dual && dut.u_cpu.id_is_valid)
                dual_issue_cycles <= dual_issue_cycles + 1;

            timer_insts <= timer_insts
                         + (dut.u_cpu.mem_wb_valid_0 ? 32'd1 : 32'd0)
                         + (dut.u_cpu.mem_wb_valid_1 ? 32'd1 : 32'd0);
            if (dut.u_cpu.mem_wb_valid_0)
                wb_slot0_commits <= wb_slot0_commits + 1;
            if (dut.u_cpu.mem_wb_valid_1)
                wb_slot1_commits <= wb_slot1_commits + 1;

            if ((dut.u_cpu.pc[31:0] >= 32'h00004248 && dut.u_cpu.pc[31:0] < 32'h000043b4) ||
                (dut.u_cpu.if_id_pc[31:0] >= 32'h00004248 && dut.u_cpu.if_id_pc[31:0] < 32'h000043b4) ||
                (dut.u_cpu.id_is_pc[31:0] >= 32'h00004248 && dut.u_cpu.id_is_pc[31:0] < 32'h000043b4) ||
                (dut.u_cpu.is_ex_pc[31:0] >= 32'h00004248 && dut.u_cpu.is_ex_pc[31:0] < 32'h000043b4))
                seen_main <= 1'b1;

            if ((dut.u_cpu.pc[31:0] >= 32'h00001574 && dut.u_cpu.pc[31:0] < 32'h00001cf0) ||
                (dut.u_cpu.if_id_pc[31:0] >= 32'h00001574 && dut.u_cpu.if_id_pc[31:0] < 32'h00001cf0) ||
                (dut.u_cpu.id_is_pc[31:0] >= 32'h00001574 && dut.u_cpu.id_is_pc[31:0] < 32'h00001cf0) ||
                (dut.u_cpu.is_ex_pc[31:0] >= 32'h00001574 && dut.u_cpu.is_ex_pc[31:0] < 32'h00001cf0))
                seen_core_mark <= 1'b1;

            if ((dut.u_cpu.pc[31:0] >= 32'h00001344 && dut.u_cpu.pc[31:0] < 32'h000013f8) ||
                (dut.u_cpu.if_id_pc[31:0] >= 32'h00001344 && dut.u_cpu.if_id_pc[31:0] < 32'h000013f8) ||
                (dut.u_cpu.id_is_pc[31:0] >= 32'h00001344 && dut.u_cpu.id_is_pc[31:0] < 32'h000013f8) ||
                (dut.u_cpu.is_ex_pc[31:0] >= 32'h00001344 && dut.u_cpu.is_ex_pc[31:0] < 32'h000013f8))
                seen_printf <= 1'b1;

            if ((dut.u_cpu.is_ex_valid_0 && (dut.u_cpu.is_ex_pc[31:0] >= 32'h00001418 && dut.u_cpu.is_ex_pc[31:0] < 32'h00001428)) ||
                (dut.u_cpu.is_ex_valid_1 && (dut.u_cpu.is_ex_pc[31:0] + 32'd4 >= 32'h00001418 && dut.u_cpu.is_ex_pc[31:0] + 32'd4 < 32'h00001428)))
                seen_good_trap <= 1'b1;

            if ((dut.u_cpu.is_ex_valid_0 && (dut.u_cpu.is_ex_pc[31:0] >= 32'h00001400 && dut.u_cpu.is_ex_pc[31:0] < 32'h00001418)) ||
                (dut.u_cpu.is_ex_valid_1 && (dut.u_cpu.is_ex_pc[31:0] + 32'd4 >= 32'h00001400 && dut.u_cpu.is_ex_pc[31:0] + 32'd4 < 32'h00001418)))
                seen_bad_trap <= 1'b1;

            if (!seen_ebreak &&
                ((dut.u_cpu.is_ex_valid_0 && (dut.u_cpu.is_ex_pc[31:0] == HALT_PC)) ||
                 (dut.u_cpu.is_ex_valid_1 && (dut.u_cpu.is_ex_pc[31:0] + 32'd4 == HALT_PC)))) begin
                seen_ebreak <= 1'b1;
                ebreak_drain_cycles <= 300;
            end

            if (seen_ebreak && ebreak_drain_cycles > 0)
                ebreak_drain_cycles <= ebreak_drain_cycles - 1;

            if (seen_ebreak && ebreak_drain_cycles == 1) begin
                if (seen_good_trap && !seen_bad_trap)
                    $display("\nPASS: perf+L2 CoreMark reached hit_good_trap");
                else
                    $display("\nFAIL: perf+L2 CoreMark hit halt without good_trap");
                $display("cycles=%0d insts=%0d uart_bytes=%0d pc=0x%08h", timer_cycles, timer_insts, uart_count, dut.u_cpu.pc[31:0]);
                $display("seen_main=%0d seen_core_mark=%0d seen_printf=%0d seen_good_trap=%0d seen_bad_trap=%0d a0=%0d",
                         seen_main, seen_core_mark, seen_printf, seen_good_trap, seen_bad_trap, dut.u_cpu.u_regfile.regs[10]);
                $display("stall_data=%0d stall_mem=%0d stall_replay=%0d flush=%0d dual_issue=%0d wb0=%0d wb1=%0d",
                         stall_data_cycles, stall_mem_cycles, stall_replay_cycles, flush_cycles,
                         dual_issue_cycles, wb_slot0_commits, wb_slot1_commits);
                $finish;
            end

            if ((cycle % 1000000) == 0 && cycle != 0)
                $display("heartbeat cycle=%0d pc=0x%08h insts=%0d", cycle, dut.u_cpu.pc[31:0], timer_insts);

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: cycle=%0d pc=0x%08h", cycle, dut.u_cpu.pc[31:0]);
                $finish;
            end
        end
    end

    initial begin
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
    end
endmodule
