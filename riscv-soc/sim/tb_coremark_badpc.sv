module tb_coremark_badpc;
    localparam int MEM_SIZE = 2 * 1024 * 1024;
    localparam int MAX_CYCLES = 2000000;
    localparam [63:0] UART_BASE   = 64'h0000_0000_6000_0000;
    localparam [63:0] TIMER_BASE  = 64'h0000_0000_6004_0000;
    logic clk = 0, rst_n; always #5 clk = ~clk;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;
    rv64_superscalar_6stage cpu(.*);
    logic [7:0] mem [0:MEM_SIZE-1];
    integer i, cycle = 0;
    logic [31:0] timer_cycles = 0, timer_insts = 0;
    logic mem_touch = 0;
    logic [31:0] hist_pc [0:15];
    logic [63:0] hist_ra [0:15], hist_sp [0:15];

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
            end else begin
                read_byte = 8'h00;
            end
        end
    endfunction

    task automatic write_mem_byte(input [63:0] addr, input [7:0] data);
        begin if (addr < MEM_SIZE) mem[addr[20:0]] = data; end
    endtask
    task automatic handle_store(input [63:0] addr,input [63:0] data,input [2:0] funct3);
        begin
            case (funct3)
                3'b000: write_mem_byte(addr + 64'd0, data[7:0]);
                3'b001: begin write_mem_byte(addr + 64'd0, data[7:0]); write_mem_byte(addr + 64'd1, data[15:8]); end
                3'b010: begin write_mem_byte(addr + 64'd0, data[7:0]); write_mem_byte(addr + 64'd1, data[15:8]); write_mem_byte(addr + 64'd2, data[23:16]); write_mem_byte(addr + 64'd3, data[31:24]); end
                default: begin write_mem_byte(addr + 64'd0, data[7:0]); write_mem_byte(addr + 64'd1, data[15:8]); write_mem_byte(addr + 64'd2, data[23:16]); write_mem_byte(addr + 64'd3, data[31:24]); write_mem_byte(addr + 64'd4, data[39:32]); write_mem_byte(addr + 64'd5, data[47:40]); write_mem_byte(addr + 64'd6, data[55:48]); write_mem_byte(addr + 64'd7, data[63:56]); end
            endcase
        end
    endtask

    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) mem[i] = 8'h00;
        $readmemh("software/workload/ucas-cod/benchmark/perf_test/coremark/rv64i_loop1/sim/coremark.hex", mem);
    end

    assign imem_arready = 1'b1;
    assign imem_rvalid = imem_arvalid;
    assign imem_rdata = {read_byte(imem_araddr + 64'd15), read_byte(imem_araddr + 64'd14), read_byte(imem_araddr + 64'd13), read_byte(imem_araddr + 64'd12), read_byte(imem_araddr + 64'd11), read_byte(imem_araddr + 64'd10), read_byte(imem_araddr + 64'd9),  read_byte(imem_araddr + 64'd8), read_byte(imem_araddr + 64'd7),  read_byte(imem_araddr + 64'd6), read_byte(imem_araddr + 64'd5),  read_byte(imem_araddr + 64'd4), read_byte(imem_araddr + 64'd3),  read_byte(imem_araddr + 64'd2), read_byte(imem_araddr + 64'd1),  read_byte(imem_araddr + 64'd0)};
    assign dmem_arready = 1'b1;
    assign dmem_rvalid = dmem_arvalid;
    assign dmem_rdata = ({read_byte(dmem_araddr + 64'd15), read_byte(dmem_araddr + 64'd14), read_byte(dmem_araddr + 64'd13), read_byte(dmem_araddr + 64'd12), read_byte(dmem_araddr + 64'd11), read_byte(dmem_araddr + 64'd10), read_byte(dmem_araddr + 64'd9),  read_byte(dmem_araddr + 64'd8), read_byte(dmem_araddr + 64'd7),  read_byte(dmem_araddr + 64'd6), read_byte(dmem_araddr + 64'd5),  read_byte(dmem_araddr + 64'd4), read_byte(dmem_araddr + 64'd3),  read_byte(dmem_araddr + 64'd2), read_byte(dmem_araddr + 64'd1),  read_byte(dmem_araddr + 64'd0)}) ^ {4{timer_cycles, timer_insts}} ^ {4{timer_cycles, timer_insts}} ^ {128{mem_touch}} ^ {128{mem_touch}};
    assign dmem_awready = 1'b1;
    assign dmem_wready = 1'b1;
    assign dmem_bvalid = dmem_awvalid && dmem_wvalid;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;
            timer_cycles <= timer_cycles + 1;
            if (cpu.mem_wb_valid_0) timer_insts <= timer_insts + 1;
            if (cpu.mem_wb_valid_1) timer_insts <= timer_insts + 1;
            for (i = 15; i > 0; i = i - 1) begin
                hist_pc[i] <= hist_pc[i-1];
                hist_ra[i] <= hist_ra[i-1];
                hist_sp[i] <= hist_sp[i-1];
            end
            hist_pc[0] <= cpu.pc[31:0];
            hist_ra[0] <= cpu.u_regfile.regs[1];
            hist_sp[0] <= cpu.u_regfile.regs[2];
            if (dmem_awvalid && dmem_wvalid) begin
                if (cpu.u_lsu.addr_reg != UART_BASE && cpu.u_lsu.addr_reg != (UART_BASE + 64'h4) && cpu.u_lsu.addr_reg != (TIMER_BASE + 64'h8)) begin
                    handle_store(cpu.u_lsu.addr_reg, cpu.u_lsu.wdata_reg, cpu.u_lsu.funct3_reg);
                    mem_touch <= ~mem_touch;
                end
            end
            if ((cpu.pc[31:0] > 32'h00010000) || (cpu.pc[1:0] != 2'b00)) begin
                $display("BAD_PC cycle=%0d pc=%08h ra=%016h sp=%016h a0=%016h", cycle, cpu.pc[31:0], cpu.u_regfile.regs[1], cpu.u_regfile.regs[2], cpu.u_regfile.regs[10]);
                $display("is_ex_pc=%08h is_ex_valid0=%b is_ex_jump0=%b is_ex_jalr0=%b rs1=%016h imm=%016h ex_tgt=%016h flush=%b stall_mem=%b", cpu.is_ex_pc[31:0], cpu.is_ex_valid_0, cpu.is_ex_jump_0, cpu.is_ex_jalr_0, cpu.is_ex_rs1_data_0, cpu.is_ex_imm_0, cpu.ex_branch_target, cpu.flush, cpu.stall_for_mem);
                $display("id_is_pc=%08h id0=%08h id1=%08h | if_id_pc=%08h if0=%08h if1=%08h", cpu.id_is_pc[31:0], cpu.id_is_inst_0, cpu.id_is_inst_1, cpu.if_id_pc[31:0], cpu.if_id_inst_0, cpu.if_id_inst_1);
                for (i = 15; i >= 0; i = i - 1)
                    $display("hist[%0d] pc=%08h ra=%016h sp=%016h", i, hist_pc[i], hist_ra[i], hist_sp[i]);
                $finish;
            end
            if (cycle == MAX_CYCLES) begin
                $display("TIMEOUT pc=%08h", cpu.pc[31:0]);
                $finish;
            end
        end
    end
    initial begin rst_n = 0; repeat(2) @(posedge clk); rst_n = 1; end
endmodule
