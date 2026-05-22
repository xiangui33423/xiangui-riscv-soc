module tb_l2_cpu_mprv;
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
        .PROGRAM_HEX("software/mprv_sv39_smoke.hex")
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
                if (pass) begin
                    $display("\nPASS: MPRV SV39 smoke completed");
                    $display("host_status=0x%08h cycles=%0d pc=0x%016h mstatus=0x%016h satp=0x%016h",
                             host_status, cycle,
                             dut.u_cpu.u_cpu.pc,
                             dut.u_cpu.u_cpu.u_csr.mstatus,
                             dut.u_cpu.u_cpu.csr_satp);
                end else begin
                    $display("\nFAIL: MPRV SV39 smoke failed");
                    $display("host_status=0x%08h cycles=%0d pc=0x%016h mcause=0x%016h mtval=0x%016h",
                             host_status, cycle,
                             dut.u_cpu.u_cpu.pc,
                             dut.u_cpu.u_cpu.u_csr.mcause,
                             dut.u_cpu.u_cpu.u_csr.mtval);
                    $display("mstatus=0x%016h if_vm=%b d_vm=%b mem_priv=%0d current_priv=%0d satp=0x%016h ex_addr=0x%016h dmem_phys=0x%016h",
                             dut.u_cpu.u_cpu.u_csr.mstatus,
                             dut.u_cpu.u_cpu.if_vm_enable,
                             dut.u_cpu.u_cpu.d_vm_enable,
                             dut.u_cpu.u_cpu.csr_mem_priv,
                             dut.u_cpu.u_cpu.csr_current_priv,
                             dut.u_cpu.u_cpu.csr_satp,
                             dut.u_cpu.u_cpu.ex_mem_alu_result_0,
                             dut.u_cpu.u_cpu.dmem_phys_addr);
                    $display("dtlb_hit=%b dtlb_paddr=0x%016h ptw_busy=%b ptw_done=%b ptw_fault=%b ptw_owner_if=%b ptw_addr=0x%016h",
                             dut.u_cpu.u_cpu.dtlb_hit,
                             dut.u_cpu.u_cpu.dtlb_paddr,
                             dut.u_cpu.u_cpu.ptw_busy,
                             dut.u_cpu.u_cpu.ptw_done,
                             dut.u_cpu.u_cpu.ptw_fault,
                             dut.u_cpu.u_cpu.ptw_owner_if,
                             dut.u_cpu.u_cpu.ptw_mem_araddr);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: MPRV SV39 smoke host_status=0x%08h", host_status);
                $display("pc=0x%016h mcause=0x%016h mtval=0x%016h if_vm=%b d_vm=%b mem_priv=%0d satp=0x%016h",
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.u_csr.mcause,
                         dut.u_cpu.u_cpu.u_csr.mtval,
                         dut.u_cpu.u_cpu.if_vm_enable,
                         dut.u_cpu.u_cpu.d_vm_enable,
                         dut.u_cpu.u_cpu.csr_mem_priv,
                         dut.u_cpu.u_cpu.csr_satp);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU MPRV SV39 smoke ===");
    end
endmodule
