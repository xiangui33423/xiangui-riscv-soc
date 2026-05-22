module tb_l2_cpu_external_irq;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 20000;
    localparam logic [31:0] TEST_DATA = 32'h1234BEEF;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    channel_fwd_t noc_tx;
    channel_bwd_t noc_tx_bwd;
    channel_fwd_t noc_rx_reg;
    channel_bwd_t noc_rx_bwd;

    logic        done, pass;
    logic [31:0] host_status;
    integer      cycle = 0;

    assign noc_tx_bwd.credit = '1;

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(1),
        .PROGRAM_HEX("software/external_irq_delegate_smoke.hex")
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx_reg),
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

    task automatic inject_mailbox_packet(input logic [7:0] src_addr, input logic [7:0] dst_addr, input logic [31:0] data);
        begin
            noc_rx_reg.valid <= 1'b1;
            noc_rx_reg.flit.flit_type <= FLIT_SINGLE;
            noc_rx_reg.flit.src_addr <= src_addr;
            noc_rx_reg.flit.dst_addr <= dst_addr;
            noc_rx_reg.flit.payload <= {79'b0, data};
            noc_rx_reg.vc_id <= 2'b01;
            @(posedge clk);
            noc_rx_reg <= '0;
        end
    endtask

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;

            if (noc_tx.valid) begin
                $display("WARN: unexpected NoC TX during external IRQ test src=%02h dst=%02h data=%08h",
                         noc_tx.flit.src_addr, noc_tx.flit.dst_addr, noc_tx.flit.payload[31:0]);
            end

            if (done) begin
                if (pass &&
                    (dut.u_cpu.u_cpu.u_csr.scause == 64'h8000_0000_0000_0009) &&
                    (dut.u_cpu.u_cpu.u_csr.mcause == 64'd0) &&
                    (dut.u_mmio.u_plic.pending_reg == 1'b0) &&
                    (dut.u_mmio.u_plic.in_service_reg == 1'b0) &&
                    (dut.u_mmio.u_mailbox.rx_valid_reg == 1'b0)) begin
                    $display("\nPASS: delegated external interrupt flow completed through PLIC");
                    $display("host_status=0x%08h cycles=%0d scause=0x%016h pending=%0d in_service=%0d",
                             host_status, cycle, dut.u_cpu.u_cpu.u_csr.scause,
                             dut.u_mmio.u_plic.pending_reg,
                             dut.u_mmio.u_plic.in_service_reg);
                end else begin
                    $display("\nFAIL: delegated external interrupt flow mismatch");
                    $display("host_status=0x%08h cycles=%0d scause=0x%016h mcause=0x%016h priv=%0d",
                             host_status, cycle,
                             dut.u_cpu.u_cpu.u_csr.scause,
                             dut.u_cpu.u_cpu.u_csr.mcause,
                             dut.u_cpu.u_cpu.csr_current_priv);
                    $display("plic pending=%0d in_service=%0d priority=%0d en_s=%0d threshold_s=%0d mailbox_rx_valid=%0d",
                             dut.u_mmio.u_plic.pending_reg,
                             dut.u_mmio.u_plic.in_service_reg,
                             dut.u_mmio.u_plic.priority1_reg,
                             dut.u_mmio.u_plic.enable_s_reg,
                             dut.u_mmio.u_plic.threshold_s_reg,
                             dut.u_mmio.u_mailbox.rx_valid_reg);
                    $display("mem flag=%08h status=%08h scause_lo=%08h mcause_lo=%08h claim=%08h src=%08h data=%08h",
                             dut.gen_local_mem.main_mem.mem['h2400 >> 2],
                             dut.gen_local_mem.main_mem.mem['h2408 >> 2],
                             dut.gen_local_mem.main_mem.mem['h2410 >> 2],
                             dut.gen_local_mem.main_mem.mem['h2418 >> 2],
                             dut.gen_local_mem.main_mem.mem['h2420 >> 2],
                             dut.gen_local_mem.main_mem.mem['h2428 >> 2],
                             dut.gen_local_mem.main_mem.mem['h2430 >> 2]);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: external IRQ test host_status=0x%08h", host_status);
                $display("pc=0x%016h priv=%0d scause=0x%016h mcause=0x%016h",
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.csr_current_priv,
                         dut.u_cpu.u_cpu.u_csr.scause,
                         dut.u_cpu.u_cpu.u_csr.mcause);
                $display("plic pending=%0d in_service=%0d en_s=%0d mailbox_irq=%0d",
                         dut.u_mmio.u_plic.pending_reg,
                         dut.u_mmio.u_plic.in_service_reg,
                         dut.u_mmio.u_plic.enable_s_reg,
                         dut.u_mmio.mailbox_irq);
                $finish;
            end
        end
    end

    initial begin
        noc_rx_reg = '0;
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU delegated external IRQ test ===");

        repeat (120) @(posedge clk);
        inject_mailbox_packet(8'h11, 8'h00, TEST_DATA);
    end
endmodule
