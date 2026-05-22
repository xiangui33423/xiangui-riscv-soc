module tb_l2_cpu_noc_opensbi_smp;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 250000;
    localparam int EXPECT_PACKETS = 9;

    localparam int SLOT_STATE = 0;
    localparam int SLOT_LAST_MSG = 1;
    localparam int SLOT_PING = 2;
    localparam int SLOT_PONG = 3;
    localparam int SLOT_ERROR = 4;
    localparam int SLOT_START_ADDR_LO = 5;
    localparam int SLOT_START_ADDR_HI = 6;
    localparam int SLOT_OPAQUE_LO = 7;
    localparam int SLOT_OPAQUE_HI = 8;
    localparam int SLOT_OBS_START_ADDR_LO = 9;
    localparam int SLOT_OBS_START_ADDR_HI = 10;
    localparam int SLOT_OBS_OPAQUE_LO = 11;
    localparam int SLOT_OBS_OPAQUE_HI = 12;
    localparam int SLOT_TARGET_HART = 13;

    localparam logic [31:0] START_MSG = 32'h3001_5aa5;
    localparam logic [31:0] LAST_PONG_MSG = 32'h3303_47a9;
    localparam logic [31:0] FINAL_PING = 32'h0000_1203;
    localparam logic [31:0] FINAL_PONG = 32'h0000_47a9;
    localparam logic [31:0] OPAQUE_LO = 32'h2468_ace0;
    localparam logic [31:0] OPAQUE_HI = 32'h1357_9bdf;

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
        .HART_ID(64'd0),
        .PROGRAM_HEX("software/noc_opensbi_smp.hex")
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
        .HART_ID(64'd1),
        .PROGRAM_HEX("software/noc_opensbi_smp.hex")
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

            if (node0_done && node5_done) begin
                if (node0_pass && node5_pass &&
                    (pkt_count == EXPECT_PACKETS) &&
                    (u_shared.mem[SLOT_STATE] == 32'd3) &&
                    (u_shared.mem[SLOT_LAST_MSG] == LAST_PONG_MSG) &&
                    (u_shared.mem[SLOT_PING] == FINAL_PING) &&
                    (u_shared.mem[SLOT_PONG] == FINAL_PONG) &&
                    (u_shared.mem[SLOT_ERROR] == 32'd0) &&
                    (u_shared.mem[SLOT_START_ADDR_LO] != 32'd0) &&
                    (u_shared.mem[SLOT_START_ADDR_HI] == 32'd0) &&
                    (u_shared.mem[SLOT_START_ADDR_LO] == u_shared.mem[SLOT_OBS_START_ADDR_LO]) &&
                    (u_shared.mem[SLOT_START_ADDR_HI] == u_shared.mem[SLOT_OBS_START_ADDR_HI]) &&
                    (u_shared.mem[SLOT_OPAQUE_LO] == OPAQUE_LO) &&
                    (u_shared.mem[SLOT_OPAQUE_HI] == OPAQUE_HI) &&
                    (u_shared.mem[SLOT_OBS_OPAQUE_LO] == OPAQUE_LO) &&
                    (u_shared.mem[SLOT_OBS_OPAQUE_HI] == OPAQUE_HI) &&
                    (u_shared.mem[SLOT_TARGET_HART] == 32'd1)) begin
                    $display("\nPASS: OpenSBI-like dual-hart S-mode workload completed");
                    $display("node0_status=0x%08h node5_status=0x%08h packets=%0d cycles=%0d",
                             node0_status, node5_status, pkt_count, cycle);
                end else begin
                    $display("\nFAIL: OpenSBI-like dual-hart S-mode workload mismatch");
                    $display("node0_done=%0d pass=%0d status=0x%08h", node0_done, node0_pass, node0_status);
                    $display("node5_done=%0d pass=%0d status=0x%08h", node5_done, node5_pass, node5_status);
                    $display("packets=%0d expected=%0d state=%0d error=0x%08h",
                             pkt_count, EXPECT_PACKETS, u_shared.mem[SLOT_STATE], u_shared.mem[SLOT_ERROR]);
                    $display("last_msg=0x%08h ping=0x%08h pong=0x%08h target=%0d",
                             u_shared.mem[SLOT_LAST_MSG], u_shared.mem[SLOT_PING],
                             u_shared.mem[SLOT_PONG], u_shared.mem[SLOT_TARGET_HART]);
                    $display("start_addr=%08h_%08h observed=%08h_%08h opaque=%08h_%08h observed=%08h_%08h",
                             u_shared.mem[SLOT_START_ADDR_HI], u_shared.mem[SLOT_START_ADDR_LO],
                             u_shared.mem[SLOT_OBS_START_ADDR_HI], u_shared.mem[SLOT_OBS_START_ADDR_LO],
                             u_shared.mem[SLOT_OPAQUE_HI], u_shared.mem[SLOT_OPAQUE_LO],
                             u_shared.mem[SLOT_OBS_OPAQUE_HI], u_shared.mem[SLOT_OBS_OPAQUE_LO]);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: OpenSBI-like dual-hart S-mode workload node0_done=%0d node5_done=%0d packets=%0d",
                         node0_done, node5_done, pkt_count);
                $display("node0_status=0x%08h node5_status=0x%08h", node0_status, node5_status);
                $display("state=%0d last_msg=0x%08h ping=0x%08h pong=0x%08h error=0x%08h",
                         u_shared.mem[SLOT_STATE], u_shared.mem[SLOT_LAST_MSG],
                         u_shared.mem[SLOT_PING], u_shared.mem[SLOT_PONG], u_shared.mem[SLOT_ERROR]);
                $display("node0_pc=0x%016h node5_pc=0x%016h", u_node0.u_cpu.u_cpu.pc, u_node5.u_cpu.u_cpu.pc);
                $display("node0 ic_state=%0d l2_state=%0d ic_arvalid=%0d ic_araddr=0x%016h mem_arvalid=%0d mem_araddr=0x%016h mem_rvalid=%0d",
                         u_node0.u_cpu.u_icache.state, u_node0.u_cpu.u_l2cache.state,
                         u_node0.u_cpu.l2_ic_arvalid, u_node0.u_cpu.l2_ic_araddr,
                         u_node0.mem_arvalid, u_node0.mem_araddr, u_node0.mem_rvalid);
                $display("node0 stall=%0d stall_mem=%0d stall_data=%0d stall_immu=%0d stall_replay=%0d mem_ready=%0d lsu_busy=%0d if_valid=%0d",
                         u_node0.u_cpu.u_cpu.stall, u_node0.u_cpu.u_cpu.stall_for_mem,
                         u_node0.u_cpu.u_cpu.stall_for_data, u_node0.u_cpu.u_cpu.stall_for_immu,
                         u_node0.u_cpu.u_cpu.stall_for_replay, u_node0.u_cpu.u_cpu.mem_ready,
                         u_node0.u_cpu.u_cpu.lsu_busy, u_node0.u_cpu.u_cpu.if_valid);
                $display("node0 localmem[0]=0x%08h localmem[1]=0x%08h localmem[2]=0x%08h localmem[3]=0x%08h",
                         u_node0.gen_local_mem.main_mem.mem[0],
                         u_node0.gen_local_mem.main_mem.mem[1],
                         u_node0.gen_local_mem.main_mem.mem[2],
                         u_node0.gen_local_mem.main_mem.mem[3]);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU OpenSBI-like dual-hart S-mode workload ===");
        $display("Active nodes: primary=0(hart0) secondary=5(hart1)");
        $display("Expect packets: start + 4 ping + 4 pong = %0d", EXPECT_PACKETS);
    end
endmodule
