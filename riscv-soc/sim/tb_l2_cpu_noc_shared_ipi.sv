module tb_l2_cpu_noc_shared_ipi;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 200000;
    localparam int EXPECT_PACKETS = 8;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    channel_fwd_t [15:0] local_in;
    channel_bwd_t [15:0] local_in_bwd;
    channel_fwd_t [15:0] local_out;
    channel_bwd_t [15:0] local_out_bwd;

    logic        node0_done, node0_pass;
    logic [31:0] node0_status;
    logic        node5_done, node5_pass;
    logic [31:0] node5_status;

    logic        node0_shared_rd_req, node0_shared_wr_req;
    logic [31:0] node0_shared_rd_addr, node0_shared_wr_addr, node0_shared_wr_data;
    logic [31:0] node0_shared_rd_data;
    logic        node0_shared_rd_ack, node0_shared_wr_ack;

    logic        node5_shared_rd_req, node5_shared_wr_req;
    logic [31:0] node5_shared_rd_addr, node5_shared_wr_addr, node5_shared_wr_data;
    logic [31:0] node5_shared_rd_data;
    logic        node5_shared_rd_ack, node5_shared_wr_ack;

    integer cycle = 0;
    integer pkt_count = 0;
    integer node0_shared_reads = 0;
    integer node0_shared_writes = 0;
    integer node5_shared_reads = 0;
    integer node5_shared_writes = 0;

    simple_mesh_noc u_noc (
        .clk(clk),
        .rst_n(rst_n),
        .local_in(local_in),
        .local_in_bwd(local_in_bwd),
        .local_out(local_out),
        .local_out_bwd(local_out_bwd)
    );

    shared_scratchpad_mmio_dualport u_shared (
        .clk(clk),
        .rst_n(rst_n),
        .a_rd_req(node0_shared_rd_req),
        .a_rd_addr(node0_shared_rd_addr),
        .a_rd_data(node0_shared_rd_data),
        .a_rd_ack(node0_shared_rd_ack),
        .a_wr_req(node0_shared_wr_req),
        .a_wr_addr(node0_shared_wr_addr),
        .a_wr_data(node0_shared_wr_data),
        .a_wr_ack(node0_shared_wr_ack),
        .b_rd_req(node5_shared_rd_req),
        .b_rd_addr(node5_shared_rd_addr),
        .b_rd_data(node5_shared_rd_data),
        .b_rd_ack(node5_shared_rd_ack),
        .b_wr_req(node5_shared_wr_req),
        .b_wr_addr(node5_shared_wr_addr),
        .b_wr_data(node5_shared_wr_data),
        .b_wr_ack(node5_shared_wr_ack)
    );

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(5),
        .PROGRAM_HEX("software/noc_shared_ipi_core0.hex")
    ) u_node0 (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(local_in[0]),
        .noc_tx_bwd(local_in_bwd[0]),
        .noc_rx(local_out[0]),
        .noc_rx_bwd(local_out_bwd[0]),
        .done(node0_done),
        .pass(node0_pass),
        .host_status(node0_status),
        .shared_rd_req(node0_shared_rd_req),
        .shared_rd_addr(node0_shared_rd_addr),
        .shared_rd_data(node0_shared_rd_data),
        .shared_rd_ack(node0_shared_rd_ack),
        .shared_wr_req(node0_shared_wr_req),
        .shared_wr_addr(node0_shared_wr_addr),
        .shared_wr_data(node0_shared_wr_data),
        .shared_wr_ack(node0_shared_wr_ack)
    );

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(5),
        .PEER_ID(0),
        .PROGRAM_HEX("software/noc_shared_ipi_core1.hex")
    ) u_node5 (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(local_in[5]),
        .noc_tx_bwd(local_in_bwd[5]),
        .noc_rx(local_out[5]),
        .noc_rx_bwd(local_out_bwd[5]),
        .done(node5_done),
        .pass(node5_pass),
        .host_status(node5_status),
        .shared_rd_req(node5_shared_rd_req),
        .shared_rd_addr(node5_shared_rd_addr),
        .shared_rd_data(node5_shared_rd_data),
        .shared_rd_ack(node5_shared_rd_ack),
        .shared_wr_req(node5_shared_wr_req),
        .shared_wr_addr(node5_shared_wr_addr),
        .shared_wr_data(node5_shared_wr_data),
        .shared_wr_ack(node5_shared_wr_ack)
    );

    genvar g;
    generate
        for (g = 0; g < 16; g++) begin : gen_tieoff
            if (g != 0 && g != 5) begin
                assign local_in[g] = '0;
                assign local_out_bwd[g].credit = '1;
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (rst_n) begin
            cycle = cycle + 1;

            for (int i = 0; i < 16; i++) begin
                if (local_out[i].valid) begin
                    pkt_count = pkt_count + 1;
                    $display("[NoC][%0t] node%0d rx src=%02h dst=%02h data=%08h",
                             $time, i,
                             local_out[i].flit.src_addr,
                             local_out[i].flit.dst_addr,
                             local_out[i].flit.payload[31:0]);
                end
            end

            if (node0_shared_rd_req)
                node0_shared_reads = node0_shared_reads + 1;
            if (node0_shared_wr_req)
                node0_shared_writes = node0_shared_writes + 1;
            if (node5_shared_rd_req)
                node5_shared_reads = node5_shared_reads + 1;
            if (node5_shared_wr_req)
                node5_shared_writes = node5_shared_writes + 1;

            if (node0_done && node5_done) begin
                if (node0_pass && node5_pass && (pkt_count == EXPECT_PACKETS)) begin
                    $display("\nPASS: shared scratchpad + mailbox IPI workload completed");
                    $display("node0_status=0x%08h node5_status=0x%08h packets=%0d cycles=%0d",
                             node0_status, node5_status, pkt_count, cycle);
                end else begin
                    $display("\nFAIL: shared scratchpad workload mismatch");
                    $display("node0_done=%0d pass=%0d status=0x%08h", node0_done, node0_pass, node0_status);
                    $display("node5_done=%0d pass=%0d status=0x%08h", node5_done, node5_pass, node5_status);
                    $display("packets=%0d expected=%0d cycles=%0d", pkt_count, EXPECT_PACKETS, cycle);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: shared scratchpad workload node0_done=%0d node5_done=%0d packets=%0d",
                         node0_done, node5_done, pkt_count);
                $display("node0_status=0x%08h node5_status=0x%08h", node0_status, node5_status);
                $display("node0_pc=0x%016h node5_pc=0x%016h", u_node0.u_cpu.u_cpu.pc, u_node5.u_cpu.u_cpu.pc);
                $display("node0_mcause=0x%016h mepc=0x%016h mtval=0x%016h mstatus=0x%016h mie=0x%016h mip=0x%016h",
                         u_node0.u_cpu.u_cpu.u_csr.mcause,
                         u_node0.u_cpu.u_cpu.u_csr.mepc,
                         u_node0.u_cpu.u_cpu.u_csr.mtval,
                         u_node0.u_cpu.u_cpu.u_csr.mstatus,
                         u_node0.u_cpu.u_cpu.u_csr.mie,
                         u_node0.u_cpu.u_cpu.u_csr.mip);
                $display("node5_mcause=0x%016h mepc=0x%016h mtval=0x%016h mstatus=0x%016h mie=0x%016h mip=0x%016h",
                         u_node5.u_cpu.u_cpu.u_csr.mcause,
                         u_node5.u_cpu.u_cpu.u_csr.mepc,
                         u_node5.u_cpu.u_cpu.u_csr.mtval,
                         u_node5.u_cpu.u_cpu.u_csr.mstatus,
                         u_node5.u_cpu.u_cpu.u_csr.mie,
                         u_node5.u_cpu.u_cpu.u_csr.mip);
                $display("node0_mailbox_irq=%0d node5_mailbox_irq=%0d", u_node0.mailbox_irq, u_node5.mailbox_irq);
                $display("node0_shared_rd_req=%0d wr_req=%0d rd_addr=0x%08h wr_addr=0x%08h",
                         node0_shared_rd_req, node0_shared_wr_req, node0_shared_rd_addr, node0_shared_wr_addr);
                $display("node5_shared_rd_req=%0d wr_req=%0d rd_addr=0x%08h wr_addr=0x%08h",
                         node5_shared_rd_req, node5_shared_wr_req, node5_shared_rd_addr, node5_shared_wr_addr);
                $display("shared_counts: node0 rd=%0d wr=%0d, node5 rd=%0d wr=%0d",
                         node0_shared_reads, node0_shared_writes, node5_shared_reads, node5_shared_writes);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU + shared scratchpad mailbox IPI test ===");
        $display("Active nodes: 0 <-> 5, rounds=4");
    end
endmodule
