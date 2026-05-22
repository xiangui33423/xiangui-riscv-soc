module tb_l2_cpu_isa_emul;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 40000;
    localparam int DATA64_WORD = 16'h2010 >> 2;
    localparam int DATA32_WORD = 16'h2018 >> 2;
    localparam int DBG_ADDR_WORD = 16'h2040 >> 2;
    localparam int DBG_SRC_WORD  = 16'h2048 >> 2;
    localparam int DBG_OLD_WORD  = 16'h2050 >> 2;
    localparam int DBG_NEW_WORD  = 16'h2058 >> 2;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    channel_fwd_t noc_tx;
    channel_bwd_t noc_tx_bwd;
    channel_fwd_t noc_rx;
    channel_bwd_t noc_rx_bwd;

    logic        done, pass;
    logic [31:0] host_status;
    integer      cycle = 0;

    assign noc_tx_bwd.credit = '1;
    assign noc_rx = '0;

    function automatic [63:0] dram_load64(input int word_idx);
        begin
            dram_load64 = {dut.gen_local_mem.main_mem.mem[word_idx + 1],
                           dut.gen_local_mem.main_mem.mem[word_idx]};
        end
    endfunction

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(1),
        .PROGRAM_HEX("software/isa_emul_smoke.hex")
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .done(done),
        .pass(pass),
        .host_status(host_status),
        .shared_rd_req(),
        .shared_rd_addr(),
        .shared_rd_data(32'h0),
        .shared_rd_ack(1'b0),
        .shared_wr_req(),
        .shared_wr_addr(),
        .shared_wr_data(),
        .shared_wr_ack(1'b0)
    );

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;

            if (done) begin
                if (pass && (dut.u_mmio.u_uart.last_tx == 8'h45)) begin
                    $display("\nPASS: ISA emulation smoke completed");
                    $display("host_status=0x%08h cycles=%0d pc=0x%016h last_tx=%c",
                             host_status, cycle, dut.u_cpu.u_cpu.pc, dut.u_mmio.u_uart.last_tx);
                end else begin
                    $display("\nFAIL: ISA emulation smoke failed");
                    $display("host_status=0x%08h cycles=%0d pc=0x%016h last_tx=0x%02h mcause=0x%016h mepc=0x%016h mtval=0x%016h",
                             host_status, cycle, dut.u_cpu.u_cpu.pc, dut.u_mmio.u_uart.last_tx,
                             dut.u_cpu.u_cpu.u_csr.mcause, dut.u_cpu.u_cpu.u_csr.mepc, dut.u_cpu.u_cpu.u_csr.mtval);
                    $display("x7/t2=0x%016h x28/t3=0x%016h data64=0x%016h data32=0x%08h",
                             dut.u_cpu.u_cpu.u_regfile.regs[7],
                             dut.u_cpu.u_cpu.u_regfile.regs[28],
                             dram_load64(DATA64_WORD),
                             dut.gen_local_mem.main_mem.mem[DATA32_WORD]);
                    $display("dbg_addr=0x%016h dbg_src=0x%016h dbg_old=0x%016h dbg_new=0x%016h",
                             dram_load64(DBG_ADDR_WORD),
                             dram_load64(DBG_SRC_WORD),
                             dram_load64(DBG_OLD_WORD),
                             dram_load64(DBG_NEW_WORD));
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: ISA emulation smoke host_status=0x%08h", host_status);
                $display("pc=0x%016h priv=%0d mcause=0x%016h mtval=0x%016h mstatus=0x%016h",
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.csr_current_priv,
                         dut.u_cpu.u_cpu.u_csr.mcause,
                         dut.u_cpu.u_cpu.u_csr.mtval,
                         dut.u_cpu.u_cpu.u_csr.mstatus);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU ISA emulation smoke ===");
    end
endmodule
