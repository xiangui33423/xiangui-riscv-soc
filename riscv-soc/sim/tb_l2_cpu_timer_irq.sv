module tb_l2_cpu_timer_irq;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 20000;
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

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(1),
        .PROGRAM_HEX("software/timer_irq_delegate_smoke.hex")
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

            if (noc_tx.valid) begin
                $display("WARN: unexpected NoC TX during timer IRQ test src=%02h dst=%02h data=%08h",
                         noc_tx.flit.src_addr, noc_tx.flit.dst_addr, noc_tx.flit.payload[31:0]);
            end

            if (done) begin
                if (pass &&
                    (dut.u_cpu.u_cpu.u_csr.scause == 64'h8000_0000_0000_0005) &&
                    (dut.u_cpu.u_cpu.u_csr.mcause == 64'd0)) begin
                    $display("\nPASS: delegated timer interrupt flow completed");
                    $display("host_status=0x%08h cycles=%0d scause=0x%016h",
                             host_status, cycle, dut.u_cpu.u_cpu.u_csr.scause);
                end else begin
                    $display("\nFAIL: delegated timer interrupt flow mismatch");
                    $display("host_status=0x%08h cycles=%0d scause=0x%016h mcause=0x%016h priv=%0d pc=0x%016h",
                             host_status, cycle,
                             dut.u_cpu.u_cpu.u_csr.scause,
                             dut.u_cpu.u_cpu.u_csr.mcause,
                             dut.u_cpu.u_cpu.csr_current_priv,
                             dut.u_cpu.u_cpu.pc);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: timer IRQ test host_status=0x%08h",
                         host_status);
                $display("pc=0x%016h priv=%0d mtime=%0d mtimecmp=%0d",
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.csr_current_priv,
                         dut.u_mmio.u_timer.mtime,
                         dut.u_mmio.u_timer.mtimecmp);
                $display("mcause=0x%016h scause=0x%016h mepc=0x%016h sepc=0x%016h",
                         dut.u_cpu.u_cpu.u_csr.mcause,
                         dut.u_cpu.u_cpu.u_csr.scause,
                         dut.u_cpu.u_cpu.u_csr.mepc,
                         dut.u_cpu.u_cpu.u_csr.sepc);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU delegated timer IRQ test ===");
    end
endmodule
