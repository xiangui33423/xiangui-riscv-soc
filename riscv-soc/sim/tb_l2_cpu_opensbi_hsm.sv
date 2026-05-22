module tb_l2_cpu_opensbi_hsm;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 40000;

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
        .PROGRAM_HEX("software/opensbi_like_fw_hsm.hex")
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
                $display("WARN: unexpected NoC TX during OpenSBI FW HSM smoke src=%02h dst=%02h data=%08h",
                         noc_tx.flit.src_addr, noc_tx.flit.dst_addr, noc_tx.flit.payload[31:0]);
            end

            if (done) begin
                if (pass &&
                    (dut.u_cpu.u_cpu.u_csr.mcause == 64'd9) &&
                    (dut.u_cpu.u_cpu.u_csr.scause == 64'h8000_0000_0000_0005) &&
                    (dut.u_cpu.u_cpu.csr_current_priv == 2'b01) &&
                    (dut.u_mmio.u_uart.last_tx == 8'h0a)) begin
                    $display("\nPASS: OpenSBI-like FW HSM smoke completed");
                    $display("host_status=0x%08h cycles=%0d mcause=%0d scause=0x%016h last_tx=0x%02h",
                             host_status, cycle,
                             dut.u_cpu.u_cpu.u_csr.mcause,
                             dut.u_cpu.u_cpu.u_csr.scause,
                             dut.u_mmio.u_uart.last_tx);
                end else begin
                    $display("\nFAIL: OpenSBI-like FW HSM smoke mismatch");
                    $display("host_status=0x%08h cycles=%0d pc=0x%016h priv=%0d",
                             host_status, cycle,
                             dut.u_cpu.u_cpu.pc,
                             dut.u_cpu.u_cpu.csr_current_priv);
                    $display("mcause=0x%016h scause=0x%016h mepc=0x%016h sepc=0x%016h last_tx=0x%02h",
                             dut.u_cpu.u_cpu.u_csr.mcause,
                             dut.u_cpu.u_cpu.u_csr.scause,
                             dut.u_cpu.u_cpu.u_csr.mepc,
                             dut.u_cpu.u_cpu.u_csr.sepc,
                             dut.u_mmio.u_uart.last_tx);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: OpenSBI-like FW HSM smoke host_status=0x%08h", host_status);
                $display("pc=0x%016h priv=%0d mtime=%0d mtimecmp=%0d last_tx=0x%02h",
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.csr_current_priv,
                         dut.u_mmio.u_timer.mtime,
                         dut.u_mmio.u_timer.mtimecmp,
                         dut.u_mmio.u_uart.last_tx);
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
        $display("=== L2 CPU OpenSBI-like FW HSM smoke ===");
    end
endmodule
