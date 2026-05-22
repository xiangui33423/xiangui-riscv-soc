module tb_coremark;
    localparam int MEM_SIZE = 2 * 1024 * 1024;
    localparam int MAX_CYCLES = 5000000;
    localparam [31:0] INST_EBREAK = 32'h00100073;
    localparam [63:0] UART_BASE   = 64'h0000_0000_6000_0000;
    localparam [63:0] TIMER_BASE  = 64'h0000_0000_6004_0000;
    localparam [31:0] MAIN_START      = 32'h000042b0;
    localparam [31:0] MAIN_END        = 32'h000042c0;
    localparam [31:0] CORE_MARK_START = 32'h000039ec;
    localparam [31:0] CORE_MARK_END   = 32'h00003a40;
    localparam [31:0] PRINTF_START    = 32'h00000b3c;
    localparam [31:0] PRINTF_END      = 32'h00000b80;
    localparam [31:0] HALT_PC         = 32'h00004280;
    localparam [31:0] GOOD_TRAP_START = 32'h000042a0;
    localparam [31:0] GOOD_TRAP_END   = 32'h000042b0;
    localparam [31:0] BAD_TRAP_START  = 32'h00004288;
    localparam [31:0] BAD_TRAP_END    = 32'h000042a0;

    logic clk = 0, rst_n;
    always #5 clk = ~clk;

    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;

    rv64_superscalar_6stage cpu(.*);

    logic [7:0] mem [0:MEM_SIZE-1];
    integer i;
    integer cycle = 0;
    integer uart_count = 0;
    logic [31:0] timer_cycles = 32'h0;
    logic [31:0] timer_insts  = 32'h0;
    logic seen_main = 1'b0;
    logic seen_core_mark = 1'b0;
    logic seen_printf = 1'b0;
    logic seen_good_trap = 1'b0;
    logic seen_bad_trap = 1'b0;
    logic seen_ebreak = 1'b0;
    integer ebreak_drain_cycles = 0;
    logic mem_touch = 1'b0;
    logic [63:0] halt_a0 = 64'h0;
    logic [31:0] halt_pc = 32'h0;

    function automatic logic pc_in_range(
        input [31:0] pc,
        input [31:0] start_pc,
        input [31:0] end_pc
    );
        begin
            pc_in_range = (pc >= start_pc) && (pc < end_pc);
        end
    endfunction

    function automatic [7:0] read_byte(input [63:0] addr);
        begin
            if (addr < MEM_SIZE)
                read_byte = mem[addr[20:0]];
            else if (addr >= TIMER_BASE && addr < (TIMER_BASE + 64'd16)) begin
                case (addr - TIMER_BASE)
                    64'd0: read_byte = timer_cycles[7:0];
                    64'd1: read_byte = timer_cycles[15:8];
                    64'd2: read_byte = timer_cycles[23:16];
                    64'd3: read_byte = timer_cycles[31:24];
                    64'd4: read_byte = timer_insts[7:0];
                    64'd5: read_byte = timer_insts[15:8];
                    64'd6: read_byte = timer_insts[23:16];
                    64'd7: read_byte = timer_insts[31:24];
                    default: read_byte = 8'h00;
                endcase
            end else if (addr == (UART_BASE + 64'h8)) begin
                read_byte = 8'h00; // UART status: TX FIFO never full
            end else begin
                read_byte = 8'h00;
            end
        end
    endfunction

    task automatic write_mem_byte(input [63:0] addr, input [7:0] data);
        begin
            if (addr < MEM_SIZE) mem[addr[20:0]] = data;
        end
    endtask

    task automatic handle_store(
        input [63:0] addr,
        input [63:0] data,
        input [2:0]  funct3
    );
        begin
            case (funct3)
                3'b000: write_mem_byte(addr + 64'd0, data[7:0]);
                3'b001: begin
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                end
                3'b010: begin
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                    write_mem_byte(addr + 64'd2, data[23:16]);
                    write_mem_byte(addr + 64'd3, data[31:24]);
                end
                default: begin
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                    write_mem_byte(addr + 64'd2, data[23:16]);
                    write_mem_byte(addr + 64'd3, data[31:24]);
                    write_mem_byte(addr + 64'd4, data[39:32]);
                    write_mem_byte(addr + 64'd5, data[47:40]);
                    write_mem_byte(addr + 64'd6, data[55:48]);
                    write_mem_byte(addr + 64'd7, data[63:56]);
                end
            endcase
        end
    endtask

    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) mem[i] = 8'h00;
        $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex", mem);
        $display("Loaded coremark.hex");
    end

    assign imem_arready = 1'b1;
    assign imem_rvalid = imem_arvalid;
    always @(imem_araddr) begin
        imem_rdata = {read_byte(imem_araddr + 64'd15), read_byte(imem_araddr + 64'd14),
                      read_byte(imem_araddr + 64'd13), read_byte(imem_araddr + 64'd12),
                      read_byte(imem_araddr + 64'd11), read_byte(imem_araddr + 64'd10),
                      read_byte(imem_araddr + 64'd9),  read_byte(imem_araddr + 64'd8),
                      read_byte(imem_araddr + 64'd7),  read_byte(imem_araddr + 64'd6),
                      read_byte(imem_araddr + 64'd5),  read_byte(imem_araddr + 64'd4),
                      read_byte(imem_araddr + 64'd3),  read_byte(imem_araddr + 64'd2),
                      read_byte(imem_araddr + 64'd1),  read_byte(imem_araddr + 64'd0)};
    end

    assign dmem_arready = 1'b1;
    assign dmem_rvalid = dmem_arvalid;
    always @(dmem_araddr or mem_touch or timer_cycles or timer_insts) begin
        dmem_rdata = {read_byte(dmem_araddr + 64'd15), read_byte(dmem_araddr + 64'd14),
                      read_byte(dmem_araddr + 64'd13), read_byte(dmem_araddr + 64'd12),
                      read_byte(dmem_araddr + 64'd11), read_byte(dmem_araddr + 64'd10),
                      read_byte(dmem_araddr + 64'd9),  read_byte(dmem_araddr + 64'd8),
                      read_byte(dmem_araddr + 64'd7),  read_byte(dmem_araddr + 64'd6),
                      read_byte(dmem_araddr + 64'd5),  read_byte(dmem_araddr + 64'd4),
                      read_byte(dmem_araddr + 64'd3),  read_byte(dmem_araddr + 64'd2),
                      read_byte(dmem_araddr + 64'd1),  read_byte(dmem_araddr + 64'd0)};
    end
    assign dmem_awready = 1'b1;
    assign dmem_wready = 1'b1;
    assign dmem_bvalid = dmem_awvalid && dmem_wvalid;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;
            timer_cycles <= timer_cycles + 32'd1;

            if (cpu.mem_wb_valid_0)
                timer_insts <= timer_insts + 32'd1;
            if (cpu.mem_wb_valid_1)
                timer_insts <= timer_insts + 32'd1;

            if ((cpu.pc[31:0] >= MAIN_START && cpu.pc[31:0] < MAIN_END) ||
                (cpu.if_id_pc[31:0] >= MAIN_START && cpu.if_id_pc[31:0] < MAIN_END) ||
                (cpu.id_is_pc[31:0] >= MAIN_START && cpu.id_is_pc[31:0] < MAIN_END) ||
                (cpu.is_ex_pc[31:0] >= MAIN_START && cpu.is_ex_pc[31:0] < MAIN_END))
                seen_main <= 1'b1;

            if ((cpu.pc[31:0] >= CORE_MARK_START && cpu.pc[31:0] < CORE_MARK_END) ||
                (cpu.if_id_pc[31:0] >= CORE_MARK_START && cpu.if_id_pc[31:0] < CORE_MARK_END) ||
                (cpu.id_is_pc[31:0] >= CORE_MARK_START && cpu.id_is_pc[31:0] < CORE_MARK_END) ||
                (cpu.is_ex_pc[31:0] >= CORE_MARK_START && cpu.is_ex_pc[31:0] < CORE_MARK_END))
                seen_core_mark <= 1'b1;

            if ((cpu.pc[31:0] >= PRINTF_START && cpu.pc[31:0] < PRINTF_END) ||
                (cpu.if_id_pc[31:0] >= PRINTF_START && cpu.if_id_pc[31:0] < PRINTF_END) ||
                (cpu.id_is_pc[31:0] >= PRINTF_START && cpu.id_is_pc[31:0] < PRINTF_END) ||
                (cpu.is_ex_pc[31:0] >= PRINTF_START && cpu.is_ex_pc[31:0] < PRINTF_END))
                seen_printf <= 1'b1;

            if ((cpu.is_ex_valid_0 &&
                 pc_in_range(cpu.is_ex_pc[31:0], GOOD_TRAP_START, GOOD_TRAP_END)) ||
                (cpu.is_ex_valid_1 &&
                 pc_in_range(cpu.is_ex_pc[31:0] + 32'd4, GOOD_TRAP_START, GOOD_TRAP_END)))
                seen_good_trap <= 1'b1;

            if ((cpu.is_ex_valid_0 &&
                 pc_in_range(cpu.is_ex_pc[31:0], BAD_TRAP_START, BAD_TRAP_END)) ||
                (cpu.is_ex_valid_1 &&
                 pc_in_range(cpu.is_ex_pc[31:0] + 32'd4, BAD_TRAP_START, BAD_TRAP_END)))
                seen_bad_trap <= 1'b1;

            if (dmem_awvalid && dmem_wvalid) begin
                if (cpu.u_lsu.addr_reg == (UART_BASE + 64'h4) || cpu.u_lsu.addr_reg == UART_BASE) begin
                    $write("%c", cpu.u_lsu.wdata_reg[7:0]);
                    $fflush();
                    uart_count <= uart_count + 1;
                end else if (cpu.u_lsu.addr_reg == (TIMER_BASE + 64'h8)) begin
                    // ignore timer control writes in this simple model
                end else begin
                    handle_store(cpu.u_lsu.addr_reg, cpu.u_lsu.wdata_reg, cpu.u_lsu.funct3_reg);
                    mem_touch <= ~mem_touch;
                end
            end

            if (!seen_ebreak &&
                ((cpu.is_ex_valid_0 && (cpu.is_ex_pc[31:0] == HALT_PC)) ||
                 (cpu.is_ex_valid_1 && (cpu.is_ex_pc[31:0] + 32'd4 == HALT_PC)))) begin
                seen_ebreak <= 1'b1;
                ebreak_drain_cycles <= 200;
                halt_a0 <= cpu.u_regfile.regs[10];
                if (cpu.is_ex_valid_0 && (cpu.is_ex_pc[31:0] == HALT_PC))
                    halt_pc <= cpu.is_ex_pc[31:0];
                else
                    halt_pc <= cpu.is_ex_pc[31:0] + 32'd4;
            end

            if (seen_ebreak && ebreak_drain_cycles > 0) begin
                ebreak_drain_cycles <= ebreak_drain_cycles - 1;
            end

            if (seen_ebreak && ebreak_drain_cycles == 1) begin
                if (seen_good_trap && !seen_bad_trap && halt_a0 == 64'h0) begin
                    $display("\nPASS: CoreMark reached hit_good_trap");
                end else begin
                    $display("\nFAIL: CoreMark halted without hit_good_trap");
                end
                $display("cycles=%0d insts=%0d uart_bytes=%0d pc=0x%08h halt_pc=0x%08h halt_a0=%0d", timer_cycles, timer_insts, uart_count, cpu.pc[31:0], halt_pc, halt_a0);
                $display("seen_main=%0d seen_core_mark=%0d seen_printf=%0d seen_good_trap=%0d seen_bad_trap=%0d", seen_main, seen_core_mark, seen_printf, seen_good_trap, seen_bad_trap);
                $finish;
            end

            if ((cycle % 1000000) == 0 && cycle != 0) begin
                $display("heartbeat cycle=%0d pc=0x%08h insts=%0d seen_good_trap=%0d", cycle, cpu.pc[31:0], timer_insts, seen_good_trap);
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: cycle=%0d pc=0x%08h if_id_inst0=0x%08h if_id_inst1=0x%08h", cycle, cpu.pc[31:0], cpu.if_id_inst_0, cpu.if_id_inst_1);
                $display("id_is_inst0=0x%08h id_is_inst1=0x%08h ex_mem_addr=0x%08h", cpu.id_is_inst_0, cpu.id_is_inst_1, cpu.ex_mem_alu_result_0[31:0]);
                $display("seen_main=%0d seen_core_mark=%0d seen_printf=%0d seen_good_trap=%0d seen_bad_trap=%0d", seen_main, seen_core_mark, seen_printf, seen_good_trap, seen_bad_trap);
                $finish;
            end
        end
    end

    initial begin
        rst_n = 0;
        repeat(2) @(posedge clk);
        rst_n = 1;
    end
endmodule
