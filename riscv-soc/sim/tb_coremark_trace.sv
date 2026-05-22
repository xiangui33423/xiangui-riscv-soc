module tb_coremark_trace;
    localparam int MEM_SIZE = 2 * 1024 * 1024;
    localparam int MAX_CYCLES = 800;
    localparam [31:0] INST_EBREAK = 32'h00100073;
    localparam [63:0] UART_BASE   = 64'h0000_0000_6000_0000;
    localparam [63:0] TIMER_BASE  = 64'h0000_0000_6004_0000;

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
    logic [31:0] timer_cycles = 32'h0;
    logic [31:0] timer_insts  = 32'h0;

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
                read_byte = 8'h00;
            end else begin
                read_byte = 8'h00;
            end
        end
    endfunction

    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) mem[i] = 8'h00;
        $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex", mem);
        $display("Loaded coremark.hex");
    end

    assign imem_arready = 1'b1;
    assign imem_rvalid = imem_arvalid;
    assign imem_rdata = {read_byte(imem_araddr + 64'd15), read_byte(imem_araddr + 64'd14),
                         read_byte(imem_araddr + 64'd13), read_byte(imem_araddr + 64'd12),
                         read_byte(imem_araddr + 64'd11), read_byte(imem_araddr + 64'd10),
                         read_byte(imem_araddr + 64'd9),  read_byte(imem_araddr + 64'd8),
                         read_byte(imem_araddr + 64'd7),  read_byte(imem_araddr + 64'd6),
                         read_byte(imem_araddr + 64'd5),  read_byte(imem_araddr + 64'd4),
                         read_byte(imem_araddr + 64'd3),  read_byte(imem_araddr + 64'd2),
                         read_byte(imem_araddr + 64'd1),  read_byte(imem_araddr + 64'd0)};

    assign dmem_arready = 1'b1;
    assign dmem_rvalid = dmem_arvalid;
    assign dmem_rdata = {read_byte(dmem_araddr + 64'd15), read_byte(dmem_araddr + 64'd14),
                         read_byte(dmem_araddr + 64'd13), read_byte(dmem_araddr + 64'd12),
                         read_byte(dmem_araddr + 64'd11), read_byte(dmem_araddr + 64'd10),
                         read_byte(dmem_araddr + 64'd9),  read_byte(dmem_araddr + 64'd8),
                         read_byte(dmem_araddr + 64'd7),  read_byte(dmem_araddr + 64'd6),
                         read_byte(dmem_araddr + 64'd5),  read_byte(dmem_araddr + 64'd4),
                         read_byte(dmem_araddr + 64'd3),  read_byte(dmem_araddr + 64'd2),
                         read_byte(dmem_araddr + 64'd1),  read_byte(dmem_araddr + 64'd0)};
    assign dmem_awready = 1'b1;
    assign dmem_wready = 1'b1;
    assign dmem_bvalid = dmem_awvalid && dmem_wvalid;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;
            timer_cycles <= timer_cycles + 32'd1;
            if (cpu.mem_wb_valid_0) timer_insts <= timer_insts + 32'd1;
            if (cpu.mem_wb_valid_1) timer_insts <= timer_insts + 32'd1;

            if ((cpu.pc[31:0] >= 32'h000042f0 && cpu.pc[31:0] <= 32'h00004320) ||
                (cpu.if_id_pc[31:0] >= 32'h000042f0 && cpu.if_id_pc[31:0] <= 32'h00004320) ||
                (cpu.id_is_pc[31:0] >= 32'h000042f0 && cpu.id_is_pc[31:0] <= 32'h00004320) ||
                (cpu.is_ex_pc[31:0] >= 32'h000042f0 && cpu.is_ex_pc[31:0] <= 32'h00004320) ||
                (cpu.pc[31:0] >= 32'h000039d0 && cpu.pc[31:0] <= 32'h00003a40) ||
                (cpu.if_id_pc[31:0] >= 32'h000039d0 && cpu.if_id_pc[31:0] <= 32'h00003a40) ||
                (cpu.id_is_pc[31:0] >= 32'h000039d0 && cpu.id_is_pc[31:0] <= 32'h00003a40) ||
                (cpu.is_ex_pc[31:0] >= 32'h000039d0 && cpu.is_ex_pc[31:0] <= 32'h00003a40)) begin
                $display("cyc=%0d pc=%08h if_id_pc=%08h if0=%08h if1=%08h id_is_pc=%08h id0=%08h id1=%08h is_ex_pc=%08h ex_valid0=%0d ex_jump0=%0d ex_rd0=%0d ex_alu0=%08h br_tgt=%08h flush=%0d stall=%0d replay=%0d",
                    cycle, cpu.pc[31:0], cpu.if_id_pc[31:0], cpu.if_id_inst_0, cpu.if_id_inst_1,
                    cpu.id_is_pc[31:0], cpu.id_is_inst_0, cpu.id_is_inst_1, cpu.is_ex_pc[31:0],
                    cpu.is_ex_valid_0, cpu.is_ex_jump_0, cpu.is_ex_rd_0, cpu.ex_alu_result_0[31:0], cpu.ex_branch_target[31:0], cpu.flush, cpu.stall, cpu.stall_for_replay);
            end

            if (dmem_awvalid && dmem_wvalid && (cpu.u_lsu.addr_reg == UART_BASE + 64'h4)) begin
                $display("UART write cycle=%0d char=%02x", cycle, cpu.u_lsu.wdata_reg[7:0]);
            end

            if (cycle == MAX_CYCLES || (cpu.if_id_valid && (cpu.if_id_inst_0 == INST_EBREAK || cpu.if_id_inst_1 == INST_EBREAK))) begin
                $display("STOP cyc=%0d pc=%08h a0=%08h", cycle, cpu.pc[31:0], cpu.u_regfile.regs[10][31:0]);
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
