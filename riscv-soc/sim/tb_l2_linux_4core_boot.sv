module tb_l2_linux_4core_boot #(
    parameter int NUM_HARTS = 4,
    parameter int MAX_CYCLES = 2_000_000_000,
    parameter int MEM_BYTES = 32 * 1024 * 1024,
    parameter logic [63:0] TIMER_MTIME_STEP = 64'h0000_0000_0000_0100,
    parameter int PROGRESS_INTERVAL = 5_000_000,
    parameter bit STOP_ON_ALL_HART_HANDOFF = 1'b1
) (
    input logic clk,
    input logic rst_n
);
    import noc_pkg::*;

    localparam logic [63:0] DRAM_BASE = 64'h0000_0000_8000_0000;
    localparam logic [63:0] INV_BASE  = 64'h0;
    localparam logic [63:0] INV_SIZE  = 64'h0000_0000_0400_0000;

    localparam int INIT_LEN = 15;
    localparam int SMP_LEN  = 25;
    localparam int PANIC_LEN = 12;
    localparam int USER_LEN = 19;
    localparam int UART_HIST_LEN = 4096;
    localparam logic [63:0] DEBUG_BOOT_CPU_HARTID_ADDR = 64'h0000_0000_80a9_40b0;
    localparam logic [63:0] DEBUG_CPUID_TO_HARTID_ADDR = 64'h0000_0000_8064_0fd8;
    localparam logic [63:0] DEBUG_NR_CPU_IDS_ADDR      = 64'h0000_0000_80a9_3260;
    localparam logic [63:0] DEBUG_ISA_FALLBACK_ADDR    = 64'h0000_0000_8040_0ba8;

    channel_fwd_t [15:0] local_in;
    channel_bwd_t [15:0] local_in_bwd;
    channel_fwd_t [15:0] local_out;
    channel_bwd_t [15:0] local_out_bwd;

    logic [NUM_HARTS-1:0] node_done;
    logic [NUM_HARTS-1:0] node_pass;
    logic [31:0]          node_status [NUM_HARTS];

    logic [NUM_HARTS-1:0] shared_rd_req;
    logic [31:0]         shared_rd_addr [NUM_HARTS];
    logic [31:0]         shared_rd_data [NUM_HARTS];
    logic [NUM_HARTS-1:0] shared_rd_ack;
    logic [NUM_HARTS-1:0] shared_wr_req;
    logic [31:0]         shared_wr_addr [NUM_HARTS];
    logic [31:0]         shared_wr_data [NUM_HARTS];
    logic [NUM_HARTS-1:0] shared_wr_ack;

    logic [63:0]         mem_araddr [NUM_HARTS];
    logic [NUM_HARTS-1:0] mem_arvalid;
    logic [NUM_HARTS-1:0] mem_arready;
    logic [127:0]        mem_rdata [NUM_HARTS];
    logic [NUM_HARTS-1:0] mem_rvalid;
    logic [NUM_HARTS-1:0] mem_rready;
    logic [63:0]         mem_awaddr [NUM_HARTS];
    logic [NUM_HARTS-1:0] mem_awvalid;
    logic [NUM_HARTS-1:0] mem_awready;
    logic [127:0]        mem_wdata [NUM_HARTS];
    logic [15:0]         mem_wstrb [NUM_HARTS];
    logic [NUM_HARTS-1:0] mem_wvalid;
    logic [NUM_HARTS-1:0] mem_wready;
    logic [NUM_HARTS-1:0] mem_bvalid;
    logic [NUM_HARTS-1:0] mem_bready;

    logic [NUM_HARTS-1:0] cache_inv_valid;
    logic [63:0]          cache_inv_addr [NUM_HARTS];
    logic [NUM_HARTS-1:0] cache_inv_ready;
    logic [1:0]           hart_priv [NUM_HARTS];
    logic [NUM_HARTS-1:0] hart_coh_enable;

    logic [63:0]  dram_araddr, dram_awaddr;
    logic         dram_arvalid, dram_arready, dram_rvalid, dram_rready;
    logic         dram_awvalid, dram_awready, dram_wvalid, dram_wready, dram_bvalid, dram_bready;
    logic [127:0] dram_rdata, dram_wdata;
    logic [15:0]  dram_wstrb;

    integer cycle = 0;
    integer init_match_idx = 0;
    integer smp_match_idx = 0;
    integer user_match_idx = 0;
    integer panic_match_idx = 0;
    integer panic_post_chars = 0;
    integer panic_cycle = -1;
    logic init_seen = 1'b0;
    logic smp_seen = 1'b0;
    logic panic_seen = 1'b0;
    logic user_seen = 1'b0;

    logic [7:0] init_msg [0:INIT_LEN-1];
    logic [7:0] smp_msg  [0:SMP_LEN-1];
    logic [7:0] panic_msg [0:PANIC_LEN-1];
    logic [7:0] user_msg [0:USER_LEN-1];
    logic [7:0] uart_hist [0:UART_HIST_LEN-1];
    logic [NUM_HARTS-1:0] hart_smode_seen = '0;
    logic                 all_harts_handoff_seen = 1'b0;
    logic banner_printed = 1'b0;
    logic last_plic1_pending = 1'b0;
    logic last_plic1_in_service = 1'b0;
    logic last_plic1_irq = 1'b0;
    logic last_plic1_mailbox_irq = 1'b0;
    integer uart_hist_wr = 0;
    integer uart_hist_count = 0;

    wire any_done = |node_done;
    wire node0_uart_write = gen_nodes[0].u_node.u_mmio.u_uart.req &&
                            gen_nodes[0].u_node.u_mmio.u_uart.we &&
                            (gen_nodes[0].u_node.u_mmio.u_uart.addr[7:0] == 8'h00) &&
                            !gen_nodes[0].u_node.u_mmio.u_uart.lcr[7];
    wire [7:0] node0_uart_ch = gen_nodes[0].u_node.u_mmio.u_uart.wdata[7:0];

    task automatic process_uart_ch(input logic [7:0] ch);
        integer next_init_idx;
        integer next_smp_idx;
        integer next_panic_idx;
        integer next_user_idx;
        begin
            if (!init_seen) begin
                if (ch == init_msg[init_match_idx])
                    next_init_idx = init_match_idx + 1;
                else if (ch == init_msg[0])
                    next_init_idx = 1;
                else
                    next_init_idx = 0;

                if (next_init_idx == INIT_LEN) begin
                    init_seen = 1'b1;
                    init_match_idx = 0;
                end else begin
                    init_match_idx = next_init_idx;
                end
            end

            if (!smp_seen) begin
                if (ch == smp_msg[smp_match_idx])
                    next_smp_idx = smp_match_idx + 1;
                else if (ch == smp_msg[0])
                    next_smp_idx = 1;
                else
                    next_smp_idx = 0;

                if (next_smp_idx == SMP_LEN) begin
                    smp_seen = 1'b1;
                    smp_match_idx = 0;
                end else begin
                    smp_match_idx = next_smp_idx;
                end
            end

            if (!panic_seen) begin
                if (ch == panic_msg[panic_match_idx])
                    next_panic_idx = panic_match_idx + 1;
                else if (ch == panic_msg[0])
                    next_panic_idx = 1;
                else
                    next_panic_idx = 0;

                if (next_panic_idx == PANIC_LEN) begin
                    panic_seen = 1'b1;
                    panic_match_idx = 0;
                    panic_cycle = cycle;
                end else begin
                    panic_match_idx = next_panic_idx;
                end
            end

            if (!user_seen) begin
                if (ch == user_msg[user_match_idx])
                    next_user_idx = user_match_idx + 1;
                else if (ch == user_msg[0])
                    next_user_idx = 1;
                else
                    next_user_idx = 0;

                if (next_user_idx == USER_LEN) begin
                    user_seen = 1'b1;
                    user_match_idx = 0;
                end else begin
                    user_match_idx = next_user_idx;
                end
            end
        end
    endtask

    task automatic dump_uart_tail;
        integer i;
        integer idx;
        begin
            $display("\n--- node0 UART tail (%0d chars) ---", uart_hist_count);
            for (i = 0; i < uart_hist_count; i = i + 1) begin
                idx = (uart_hist_wr - uart_hist_count + i);
                if (idx < 0)
                    idx = idx + UART_HIST_LEN;
                $write("%c", uart_hist[idx]);
            end
            $display("\n--- end UART tail ---");
        end
    endtask

    function automatic logic [7:0] mem_peek8(input logic [63:0] phys_addr);
        logic [63:0] off;
        begin
            if ((phys_addr < DRAM_BASE) || ((phys_addr - DRAM_BASE) >= MEM_BYTES))
                mem_peek8 = 8'h00;
            else begin
                off = phys_addr - DRAM_BASE;
                mem_peek8 = u_mem.mem[off];
            end
        end
    endfunction

    function automatic logic [31:0] mem_peek32(input logic [63:0] phys_addr);
        logic [31:0] v;
        begin
            v[7:0]   = mem_peek8(phys_addr + 64'd0);
            v[15:8]  = mem_peek8(phys_addr + 64'd1);
            v[23:16] = mem_peek8(phys_addr + 64'd2);
            v[31:24] = mem_peek8(phys_addr + 64'd3);
            mem_peek32 = v;
        end
    endfunction

    function automatic logic [63:0] mem_peek64(input logic [63:0] phys_addr);
        logic [63:0] v;
        begin
            v[7:0]    = mem_peek8(phys_addr + 64'd0);
            v[15:8]   = mem_peek8(phys_addr + 64'd1);
            v[23:16]  = mem_peek8(phys_addr + 64'd2);
            v[31:24]  = mem_peek8(phys_addr + 64'd3);
            v[39:32]  = mem_peek8(phys_addr + 64'd4);
            v[47:40]  = mem_peek8(phys_addr + 64'd5);
            v[55:48]  = mem_peek8(phys_addr + 64'd6);
            v[63:56]  = mem_peek8(phys_addr + 64'd7);
            mem_peek64 = v;
        end
    endfunction

    task automatic dump_kernel_debug_state;
        integer h;
        begin
            $display("--- kernel debug state ---");
            $display("boot_cpu_hartid @0x%016h = 0x%016h",
                     DEBUG_BOOT_CPU_HARTID_ADDR, mem_peek64(DEBUG_BOOT_CPU_HARTID_ADDR));
            $display("nr_cpu_ids      @0x%016h = 0x%08h",
                     DEBUG_NR_CPU_IDS_ADDR, mem_peek32(DEBUG_NR_CPU_IDS_ADDR));
            $display("isa_fallback    @0x%016h = 0x%08h",
                     DEBUG_ISA_FALLBACK_ADDR, mem_peek32(DEBUG_ISA_FALLBACK_ADDR));
            for (h = 0; h < NUM_HARTS; h = h + 1)
                $display("cpuid_to_hartid[%0d] @0x%016h = 0x%016h",
                         h, DEBUG_CPUID_TO_HARTID_ADDR + (h * 8),
                         mem_peek64(DEBUG_CPUID_TO_HARTID_ADDR + (h * 8)));
            $display("--- end kernel debug state ---");
        end
    endtask

    simple_mesh_noc u_noc (
        .clk(clk),
        .rst_n(rst_n),
        .local_in(local_in),
        .local_in_bwd(local_in_bwd),
        .local_out(local_out),
        .local_out_bwd(local_out_bwd)
    );

    shared_scratchpad_mmio_nport #(
        .WORDS(64),
        .NUM_PORTS(NUM_HARTS)
    ) u_shared (
        .clk(clk),
        .rst_n(rst_n),
        .rd_req(shared_rd_req),
        .rd_addr(shared_rd_addr),
        .rd_data(shared_rd_data),
        .rd_ack(shared_rd_ack),
        .wr_req(shared_wr_req),
        .wr_addr(shared_wr_addr),
        .wr_data(shared_wr_data),
        .wr_ack(shared_wr_ack)
    );

    shared_l3_cache_nport_broadcast #(
        .NUM_PORTS(NUM_HARTS),
        .CACHE_SIZE(131072),
        .WAYS(8),
        .LINE_SIZE(16),
        .INV_BASE(INV_BASE),
        .INV_SIZE(INV_SIZE),
        // Nodes present full DRAM physical addresses (starting at DRAM_BASE)
        // to their private L1/L2 caches, but the shared LLC sees DRAM-offset
        // addresses because l2_cpu_noc_mailbox_node subtracts DRAM_BASE on the
        // external-memory side. Broadcast invalidates must therefore add the
        // base back before returning to the private caches, otherwise peers
        // compare a stale full physical line (0x8000_xxxx) against an
        // invalidate tagged as 0x0000_xxxx and silently keep old data.
        .CPU_ADDR_BASE(DRAM_BASE)
    ) u_shared_l3 (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_araddr(mem_araddr),
        .cpu_arvalid(mem_arvalid),
        .cpu_arready(mem_arready),
        .cpu_rdata(mem_rdata),
        .cpu_rvalid(mem_rvalid),
        .cpu_rready(mem_rready),
        .cpu_awaddr(mem_awaddr),
        .cpu_awvalid(mem_awvalid),
        .cpu_awready(mem_awready),
        .cpu_wdata(mem_wdata),
        .cpu_wstrb(mem_wstrb),
        .cpu_wvalid(mem_wvalid),
        .cpu_wready(mem_wready),
        .cpu_bvalid(mem_bvalid),
        .cpu_bready(mem_bready),
        .cpu_inv_valid(cache_inv_valid),
        .cpu_inv_addr(cache_inv_addr),
        .cpu_inv_ready(cache_inv_ready),
        .cpu_inv_enable(hart_coh_enable),
        .mem_araddr(dram_araddr),
        .mem_arvalid(dram_arvalid),
        .mem_arready(dram_arready),
        .mem_rdata(dram_rdata),
        .mem_rvalid(dram_rvalid),
        .mem_rready(dram_rready),
        .mem_awaddr(dram_awaddr),
        .mem_awvalid(dram_awvalid),
        .mem_awready(dram_awready),
        .mem_wdata(dram_wdata),
        .mem_wstrb(dram_wstrb),
        .mem_wvalid(dram_wvalid),
        .mem_wready(dram_wready),
        .mem_bvalid(dram_bvalid),
        .mem_bready(dram_bready)
    );

    axi_shared_mem_dualport #(
        .MEM_BYTES(MEM_BYTES),
        .PROGRAM_BIN("software/linux_smp_4core_boot_image.bin")
    ) u_mem (
        .clk(clk),
        .rst_n(rst_n),
        .a_axi_araddr(dram_araddr),
        .a_axi_arprot(3'b000),
        .a_axi_arvalid(dram_arvalid),
        .a_axi_arready(dram_arready),
        .a_axi_rdata(dram_rdata),
        .a_axi_rresp(),
        .a_axi_rvalid(dram_rvalid),
        .a_axi_rready(dram_rready),
        .a_axi_awaddr(dram_awaddr),
        .a_axi_awprot(3'b000),
        .a_axi_awvalid(dram_awvalid),
        .a_axi_awready(dram_awready),
        .a_axi_wdata(dram_wdata),
        .a_axi_wstrb(dram_wstrb),
        .a_axi_wvalid(dram_wvalid),
        .a_axi_wready(dram_wready),
        .a_axi_bresp(),
        .a_axi_bvalid(dram_bvalid),
        .a_axi_bready(dram_bready),
        .b_axi_araddr(64'h0),
        .b_axi_arprot(3'b000),
        .b_axi_arvalid(1'b0),
        .b_axi_arready(),
        .b_axi_rdata(),
        .b_axi_rresp(),
        .b_axi_rvalid(),
        .b_axi_rready(1'b0),
        .b_axi_awaddr(64'h0),
        .b_axi_awprot(3'b000),
        .b_axi_awvalid(1'b0),
        .b_axi_awready(),
        .b_axi_wdata(128'h0),
        .b_axi_wstrb(16'h0),
        .b_axi_wvalid(1'b0),
        .b_axi_wready(),
        .b_axi_bresp(),
        .b_axi_bvalid(),
        .b_axi_bready(1'b0)
    );

    genvar g;
    generate
        for (g = 0; g < NUM_HARTS; g++) begin : gen_nodes
            l2_cpu_noc_mailbox_node #(
                .NODE_ID(g),
                .PEER_ID((g + 1) % NUM_HARTS),
                .PROGRAM_HEX(""),
                .USE_EXTERNAL_MEM(1),
                .UART_ENABLE_CONSOLE_OUTPUT(1),
                .UART_FLUSH_CONSOLE_OUTPUT(0),
                .TIMER_MTIME_STEP(TIMER_MTIME_STEP),
                .L1_ICACHE_SIZE_BYTES(16384),
                .L1_DCACHE_SIZE_BYTES(16384),
                .L2_CACHE_SIZE_BYTES(65536),
                .L2_CACHE_WAYS(4),
                .HART_ID(64'(g)),
                .DRAM_BASE(DRAM_BASE),
                .RESET_PC(DRAM_BASE)
            ) u_node (
                .clk(clk),
                .rst_n(rst_n),
                .noc_tx(local_in[g]),
                .noc_tx_bwd(local_in_bwd[g]),
                .noc_rx(local_out[g]),
                .noc_rx_bwd(local_out_bwd[g]),
                .done(node_done[g]),
                .pass(node_pass[g]),
                .host_status(node_status[g]),
                .shared_rd_req(shared_rd_req[g]),
                .shared_rd_addr(shared_rd_addr[g]),
                .shared_rd_data(shared_rd_data[g]),
                .shared_rd_ack(shared_rd_ack[g]),
                .shared_wr_req(shared_wr_req[g]),
                .shared_wr_addr(shared_wr_addr[g]),
                .shared_wr_data(shared_wr_data[g]),
                .shared_wr_ack(shared_wr_ack[g]),
                .ext_mem_araddr(mem_araddr[g]),
                .ext_mem_arvalid(mem_arvalid[g]),
                .ext_mem_arready(mem_arready[g]),
                .ext_mem_rdata(mem_rdata[g]),
                .ext_mem_rvalid(mem_rvalid[g]),
                .ext_mem_rready(mem_rready[g]),
                .ext_mem_awaddr(mem_awaddr[g]),
                .ext_mem_awvalid(mem_awvalid[g]),
                .ext_mem_awready(mem_awready[g]),
                .ext_mem_wdata(mem_wdata[g]),
                .ext_mem_wstrb(mem_wstrb[g]),
                .ext_mem_wvalid(mem_wvalid[g]),
                .ext_mem_wready(mem_wready[g]),
                .ext_mem_bvalid(mem_bvalid[g]),
                .ext_mem_bready(mem_bready[g]),
                .cache_inv_valid(cache_inv_valid[g]),
                .cache_inv_addr(cache_inv_addr[g]),
                .cache_inv_ready(cache_inv_ready[g])
            );

            assign hart_priv[g] = u_node.u_cpu.u_cpu.csr_current_priv;
            // Keep coherence enabled only for harts that have entered the
            // Linux S-mode path. Secondary harts parked in M-mode firmware do
            // not touch the shared Linux working set, so excluding them avoids
            // a global invalidate handshake on every early-boot store.
            assign hart_coh_enable[g] = hart_smode_seen[g] || (hart_priv[g] == 2'd1);
        end
    endgenerate

    genvar tg;
    generate
        for (tg = NUM_HARTS; tg < 16; tg = tg + 1) begin : gen_tieoff
            assign local_in[tg] = '0;
            assign local_out_bwd[tg].credit = '1;
        end
    endgenerate

    initial begin
        hart_smode_seen[0] = 1'b1;
        init_msg[0]  = "<";
        init_msg[1]  = "L";
        init_msg[2]  = "I";
        init_msg[3]  = "N";
        init_msg[4]  = "U";
        init_msg[5]  = "X";
        init_msg[6]  = "-";
        init_msg[7]  = "I";
        init_msg[8]  = "N";
        init_msg[9]  = "I";
        init_msg[10] = "T";
        init_msg[11] = "-";
        init_msg[12] = "O";
        init_msg[13] = "K";
        init_msg[14] = ">";

        smp_msg[0]  = "B";
        smp_msg[1]  = "r";
        smp_msg[2]  = "o";
        smp_msg[3]  = "u";
        smp_msg[4]  = "g";
        smp_msg[5]  = "h";
        smp_msg[6]  = "t";
        smp_msg[7]  = " ";
        smp_msg[8]  = "u";
        smp_msg[9]  = "p";
        smp_msg[10] = " ";
        smp_msg[11] = "1";
        smp_msg[12] = " ";
        smp_msg[13] = "n";
        smp_msg[14] = "o";
        smp_msg[15] = "d";
        smp_msg[16] = "e";
        smp_msg[17] = ",";
        smp_msg[18] = " ";
        smp_msg[19] = "4";
        smp_msg[20] = " ";
        smp_msg[21] = "C";
        smp_msg[22] = "P";
        smp_msg[23] = "U";
        smp_msg[24] = "s";

        panic_msg[0]  = "K";
        panic_msg[1]  = "e";
        panic_msg[2]  = "r";
        panic_msg[3]  = "n";
        panic_msg[4]  = "e";
        panic_msg[5]  = "l";
        panic_msg[6]  = " ";
        panic_msg[7]  = "p";
        panic_msg[8]  = "a";
        panic_msg[9]  = "n";
        panic_msg[10] = "i";
        panic_msg[11] = "c";

        user_msg[0]  = "<";
        user_msg[1]  = "L";
        user_msg[2]  = "I";
        user_msg[3]  = "N";
        user_msg[4]  = "U";
        user_msg[5]  = "X";
        user_msg[6]  = "-";
        user_msg[7]  = "S";
        user_msg[8]  = "M";
        user_msg[9]  = "P";
        user_msg[10] = "-";
        user_msg[11] = "U";
        user_msg[12] = "S";
        user_msg[13] = "E";
        user_msg[14] = "R";
        user_msg[15] = "-";
        user_msg[16] = "O";
        user_msg[17] = "K";
        user_msg[18] = ">";
    end

    always @(posedge clk) begin
        integer n;
        integer started_count;
        if (!rst_n) begin
            banner_printed <= 1'b0;
        end else begin
            if (!banner_printed) begin
                banner_printed <= 1'b1;
                $display("=== L2 Linux 4-core SMP boot test ===");
            end

            cycle <= cycle + 1;

            for (n = 1; n < NUM_HARTS; n = n + 1)
                if (!hart_smode_seen[n] &&
                    (hart_priv[n] == 2'd1))
                    hart_smode_seen[n] <= 1'b1;

            if (node0_uart_write)
            begin
                uart_hist[uart_hist_wr] <= node0_uart_ch;
                uart_hist_wr <= (uart_hist_wr + 1) % UART_HIST_LEN;
                if (uart_hist_count < UART_HIST_LEN)
                    uart_hist_count <= uart_hist_count + 1;
                process_uart_ch(node0_uart_ch);
                if (panic_seen)
                    panic_post_chars <= panic_post_chars + 1;
            end

            if ((cycle != 0) && ((cycle % PROGRESS_INTERVAL) == 0)) begin
                $display("[progress] cycles=%0d node0_pc=0x%016h node0_ra=0x%016h node0_sp=0x%016h node1_pc=0x%016h node3_pc=0x%016h",
                         cycle,
                         gen_nodes[0].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[0].u_node.u_cpu.u_cpu.u_regfile.regs[1],
                         gen_nodes[0].u_node.u_cpu.u_cpu.u_regfile.regs[2],
                         gen_nodes[1].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[3].u_node.u_cpu.u_cpu.pc);
                $display("           hstate=[%0d %0d %0d %0d] target=%0d start=0x%08h_%08h opaque=0x%08h_%08h mbox1_rx=%0d src=0x%02h plic1(pend=%0d in_srv=%0d irq=%0d)",
                         u_shared.mem[32], u_shared.mem[33], u_shared.mem[34], u_shared.mem[35],
                         u_shared.mem[48], u_shared.mem[50], u_shared.mem[49], u_shared.mem[52], u_shared.mem[51],
                         gen_nodes[1].u_node.u_mmio.u_mailbox.rx_valid_reg,
                         gen_nodes[1].u_node.u_mmio.u_mailbox.rx_src_reg,
                         gen_nodes[1].u_node.u_mmio.u_plic.pending_reg,
                         gen_nodes[1].u_node.u_mmio.u_plic.in_service_reg,
                         gen_nodes[1].u_node.u_mmio.u_plic.irq);
                $display("           cpumap=[0x%0h 0x%0h 0x%0h 0x%0h] boot_hart=0x%0h nr_cpu_ids=0x%0h",
                         mem_peek64(DEBUG_CPUID_TO_HARTID_ADDR + 64'd0),
                         mem_peek64(DEBUG_CPUID_TO_HARTID_ADDR + 64'd8),
                         mem_peek64(DEBUG_CPUID_TO_HARTID_ADDR + 64'd16),
                         mem_peek64(DEBUG_CPUID_TO_HARTID_ADDR + 64'd24),
                         mem_peek64(DEBUG_BOOT_CPU_HARTID_ADDR),
                         mem_peek32(DEBUG_NR_CPU_IDS_ADDR));
            end

            started_count = 0;
            for (n = 0; n < NUM_HARTS; n = n + 1)
                started_count = started_count + hart_smode_seen[n];

            if ((started_count == NUM_HARTS) && !all_harts_handoff_seen) begin
                all_harts_handoff_seen <= 1'b1;
                $display("\nINFO: Linux 4-core startup reached all-hart S-mode handoff");
                $display("cycles=%0d node0_pc=0x%016h node1_pc=0x%016h node3_pc=0x%016h", cycle,
                         gen_nodes[0].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[1].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[3].u_node.u_cpu.u_cpu.pc);
                if (STOP_ON_ALL_HART_HANDOFF) begin
                    $display("PASS: Linux 4-core startup reached all-hart S-mode handoff");
                    $finish;
                end
            end

            if (!STOP_ON_ALL_HART_HANDOFF && user_seen) begin
                $display("\nPASS: Linux 4-core SMP reached userland");
                $display("cycles=%0d node0_pc=0x%016h node1_pc=0x%016h node2_pc=0x%016h node3_pc=0x%016h",
                         cycle,
                         gen_nodes[0].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[1].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[2].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[3].u_node.u_cpu.u_cpu.pc);
                $finish;
            end

            if (panic_seen && ((panic_post_chars >= 160) ||
                               ((panic_cycle >= 0) && ((cycle - panic_cycle) >= 2_000_000)))) begin
                $display("\nFAIL: Linux 4-core boot hit kernel panic");
                $display("cycles=%0d node0_pc=0x%016h node3_pc=0x%016h", cycle,
                         gen_nodes[0].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[3].u_node.u_cpu.u_cpu.pc);
                dump_kernel_debug_state();
                dump_uart_tail();
                $finish;
            end

            if (any_done) begin
                $display("\nFAIL: firmware host status triggered during Linux 4-core boot");
                for (n = 0; n < NUM_HARTS; n = n + 1)
                    if (node_done[n])
                        $display("node%0d_done=%0d pass=%0d status=0x%08h", n, node_done[n], node_pass[n], node_status[n]);
                $finish;
            end

            if (cycle >= MAX_CYCLES) begin
                $display("\nTIMEOUT: Linux 4-core SMP startup did not reach expected banner");
                $display("init_seen=%0d smp_seen=%0d user_seen=%0d started=%0d/%0d cycles=%0d",
                         init_seen, smp_seen, user_seen, started_count, NUM_HARTS, cycle);
                $display("node0_pc=0x%016h priv=%0d satp=0x%016h host=0x%08h",
                         gen_nodes[0].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[0].u_node.u_cpu.u_cpu.csr_current_priv,
                         gen_nodes[0].u_node.u_cpu.u_cpu.csr_satp,
                         node_status[0]);
                $display("node0_ra=0x%016h node0_sp=0x%016h",
                         gen_nodes[0].u_node.u_cpu.u_cpu.u_regfile.regs[1],
                         gen_nodes[0].u_node.u_cpu.u_cpu.u_regfile.regs[2]);
                $display("node1_pc=0x%016h priv=%0d satp=0x%016h host=0x%08h",
                         gen_nodes[1].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[1].u_node.u_cpu.u_cpu.csr_current_priv,
                         gen_nodes[1].u_node.u_cpu.u_cpu.csr_satp,
                         node_status[1]);
                $display("node2_pc=0x%016h priv=%0d satp=0x%016h host=0x%08h",
                         gen_nodes[2].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[2].u_node.u_cpu.u_cpu.csr_current_priv,
                         gen_nodes[2].u_node.u_cpu.u_cpu.csr_satp,
                         node_status[2]);
                $display("node3_pc=0x%016h priv=%0d satp=0x%016h host=0x%08h",
                         gen_nodes[3].u_node.u_cpu.u_cpu.pc,
                         gen_nodes[3].u_node.u_cpu.u_cpu.csr_current_priv,
                         gen_nodes[3].u_node.u_cpu.u_cpu.csr_satp,
                         node_status[3]);
                dump_kernel_debug_state();
                dump_uart_tail();
                $finish;
            end
        end
    end

    always @(posedge clk) begin
        integer p;
        if (rst_n) begin
            for (p = 0; p < NUM_HARTS; p = p + 1) begin
                if (shared_wr_req[p])
                    $display("[shared-wr] cycle=%0d port=%0d addr=0x%08h data=0x%08h",
                             cycle, p, shared_wr_addr[p], shared_wr_data[p]);
            end
            if (gen_nodes[0].u_node.u_mmio.u_mailbox.noc_tx.valid)
                $display("[mbox-tx0] cycle=%0d dst=0x%02h data=0x%08h",
                         cycle,
                         gen_nodes[0].u_node.u_mmio.u_mailbox.noc_tx.flit.dst_addr,
                         gen_nodes[0].u_node.u_mmio.u_mailbox.noc_tx.flit.payload[31:0]);
            if (gen_nodes[1].u_node.u_mmio.u_mailbox.noc_rx.valid)
                $display("[mbox-rx1] cycle=%0d src=0x%02h data=0x%08h",
                         cycle,
                         gen_nodes[1].u_node.u_mmio.u_mailbox.noc_rx.flit.src_addr,
                         gen_nodes[1].u_node.u_mmio.u_mailbox.noc_rx.flit.payload[31:0]);
            if ((gen_nodes[1].u_node.u_mmio.u_plic.pending_reg    != last_plic1_pending) ||
                (gen_nodes[1].u_node.u_mmio.u_plic.in_service_reg != last_plic1_in_service) ||
                (gen_nodes[1].u_node.u_mmio.u_plic.irq            != last_plic1_irq) ||
                (gen_nodes[1].u_node.u_mmio.mailbox_irq           != last_plic1_mailbox_irq))
                $display("[plic1] cycle=%0d pend=%0d in_service=%0d irq=%0d mailbox_irq=%0d",
                         cycle,
                         gen_nodes[1].u_node.u_mmio.u_plic.pending_reg,
                         gen_nodes[1].u_node.u_mmio.u_plic.in_service_reg,
                         gen_nodes[1].u_node.u_mmio.u_plic.irq,
                         gen_nodes[1].u_node.u_mmio.mailbox_irq);
            last_plic1_pending     <= gen_nodes[1].u_node.u_mmio.u_plic.pending_reg;
            last_plic1_in_service  <= gen_nodes[1].u_node.u_mmio.u_plic.in_service_reg;
            last_plic1_irq         <= gen_nodes[1].u_node.u_mmio.u_plic.irq;
            last_plic1_mailbox_irq <= gen_nodes[1].u_node.u_mmio.mailbox_irq;
        end
    end
endmodule
