module tb_l2_linux_smp_boot;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 1_000_000_000;
    localparam int MEM_BYTES  = 64 * 1024 * 1024;
    localparam logic [63:0] DRAM_BASE = 64'h0000_0000_8000_0000;
    localparam logic [63:0] INV_BASE  = 64'h0;
    localparam logic [63:0] INV_SIZE  = 64'h0000_0000_0400_0000;

    localparam int INIT_LEN = 15;
    localparam int GPU_LEN  = 14;
    localparam int SMP_LEN  = 25;
    localparam int USER_LEN = 19;
    localparam int SEC_LEN  = 19;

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

    logic [63:0]  mem0_araddr, mem0_awaddr, mem1_araddr, mem1_awaddr;
    logic         mem0_arvalid, mem0_arready, mem0_rvalid, mem0_rready;
    logic         mem0_awvalid, mem0_awready, mem0_wvalid, mem0_wready, mem0_bvalid, mem0_bready;
    logic [127:0] mem0_rdata, mem0_wdata;
    logic [15:0]  mem0_wstrb;
    logic         mem1_arvalid, mem1_arready, mem1_rvalid, mem1_rready;
    logic         mem1_awvalid, mem1_awready, mem1_wvalid, mem1_wready, mem1_bvalid, mem1_bready;
    logic [127:0] mem1_rdata, mem1_wdata;
    logic [15:0]  mem1_wstrb;
    logic         node0_cache_inv_valid, node5_cache_inv_valid;
    logic [63:0]  node0_cache_inv_addr, node5_cache_inv_addr;
    logic         node0_cache_inv_ready, node5_cache_inv_ready;
    logic [63:0]  dram_araddr, dram_awaddr;
    logic         dram_arvalid, dram_arready, dram_rvalid, dram_rready;
    logic         dram_awvalid, dram_awready, dram_wvalid, dram_wready, dram_bvalid, dram_bready;
    logic [127:0] dram_rdata, dram_wdata;
    logic [15:0]  dram_wstrb;

    integer cycle = 0;
    integer init_match_idx = 0;
    integer gpu_match_idx = 0;
    integer sec_match_idx = 0;
    integer smp_match_idx = 0;
    integer user_match_idx = 0;
    logic init_seen = 1'b0;
    logic gpu_seen = 1'b0;
    logic security_seen = 1'b0;
    logic smp_seen = 1'b0;
    logic user_seen = 1'b0;

    logic [7:0] init_msg [0:INIT_LEN-1];
    logic [7:0] gpu_msg  [0:GPU_LEN-1];
    logic [7:0] sec_msg  [0:SEC_LEN-1];
    logic [7:0] smp_msg  [0:SMP_LEN-1];
    logic [7:0] user_msg [0:USER_LEN-1];

    wire node0_uart_write = u_node0.u_mmio.u_uart.req &&
                            u_node0.u_mmio.u_uart.we &&
                            (u_node0.u_mmio.u_uart.addr[7:0] == 8'h00) &&
                            !u_node0.u_mmio.u_uart.lcr[7];
    wire [7:0] node0_uart_ch = u_node0.u_mmio.u_uart.wdata[7:0];

    wire node5_uart_write = u_node5.u_mmio.u_uart.req &&
                            u_node5.u_mmio.u_uart.we &&
                            (u_node5.u_mmio.u_uart.addr[7:0] == 8'h00) &&
                            !u_node5.u_mmio.u_uart.lcr[7];
    wire [7:0] node5_uart_ch = u_node5.u_mmio.u_uart.wdata[7:0];

    task automatic process_uart_ch(input logic [7:0] ch);
        integer next_init_idx;
        integer next_gpu_idx;
        integer next_sec_idx;
        integer next_smp_idx;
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

            if (!gpu_seen) begin
                if (ch == gpu_msg[gpu_match_idx])
                    next_gpu_idx = gpu_match_idx + 1;
                else if (ch == gpu_msg[0])
                    next_gpu_idx = 1;
                else
                    next_gpu_idx = 0;

                if (next_gpu_idx == GPU_LEN) begin
                    gpu_seen = 1'b1;
                    gpu_match_idx = 0;
                end else begin
                    gpu_match_idx = next_gpu_idx;
                end
            end

            if (!security_seen) begin
                if (ch == sec_msg[sec_match_idx])
                    next_sec_idx = sec_match_idx + 1;
                else if (ch == sec_msg[0])
                    next_sec_idx = 1;
                else
                    next_sec_idx = 0;

                if (next_sec_idx == SEC_LEN) begin
                    security_seen = 1'b1;
                    sec_match_idx = 0;
                end else begin
                    sec_match_idx = next_sec_idx;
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

    shared_l3_cache_dualport_broadcast #(
        .CACHE_SIZE(131072),
        .WAYS(8),
        .LINE_SIZE(16),
        .INV_BASE(INV_BASE),
        .INV_SIZE(INV_SIZE),
        .CPU_ADDR_BASE(DRAM_BASE)
    ) u_shared_l3 (
        .clk(clk),
        .rst_n(rst_n),
        .a_araddr(mem0_araddr),
        .a_arvalid(mem0_arvalid),
        .a_arready(mem0_arready),
        .a_rdata(mem0_rdata),
        .a_rvalid(mem0_rvalid),
        .a_rready(mem0_rready),
        .a_awaddr(mem0_awaddr),
        .a_awvalid(mem0_awvalid),
        .a_awready(mem0_awready),
        .a_wdata(mem0_wdata),
        .a_wstrb(mem0_wstrb),
        .a_wvalid(mem0_wvalid),
        .a_wready(mem0_wready),
        .a_bvalid(mem0_bvalid),
        .a_bready(mem0_bready),
        .a_inv_valid(node0_cache_inv_valid),
        .a_inv_addr(node0_cache_inv_addr),
        .a_inv_ready(node0_cache_inv_ready),
        .b_araddr(mem1_araddr),
        .b_arvalid(mem1_arvalid),
        .b_arready(mem1_arready),
        .b_rdata(mem1_rdata),
        .b_rvalid(mem1_rvalid),
        .b_rready(mem1_rready),
        .b_awaddr(mem1_awaddr),
        .b_awvalid(mem1_awvalid),
        .b_awready(mem1_awready),
        .b_wdata(mem1_wdata),
        .b_wstrb(mem1_wstrb),
        .b_wvalid(mem1_wvalid),
        .b_wready(mem1_wready),
        .b_bvalid(mem1_bvalid),
        .b_bready(mem1_bready),
        .b_inv_valid(node5_cache_inv_valid),
        .b_inv_addr(node5_cache_inv_addr),
        .b_inv_ready(node5_cache_inv_ready),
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
        .PROGRAM_BIN("software/linux_smp_boot_image.bin")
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

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(5),
        .ENABLE_GPU(1'b1),
        .PROGRAM_HEX(""),
        .USE_EXTERNAL_MEM(1),
        .UART_ENABLE_CONSOLE_OUTPUT(1),
        .UART_FLUSH_CONSOLE_OUTPUT(1),
        .HART_ID(64'd0),
        .DRAM_BASE(DRAM_BASE),
        .RESET_PC(DRAM_BASE)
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
        .shared_wr_ack(node0_shared_wr_ack),
        .ext_mem_araddr(mem0_araddr),
        .ext_mem_arvalid(mem0_arvalid),
        .ext_mem_arready(mem0_arready),
        .ext_mem_rdata(mem0_rdata),
        .ext_mem_rvalid(mem0_rvalid),
        .ext_mem_rready(mem0_rready),
        .ext_mem_awaddr(mem0_awaddr),
        .ext_mem_awvalid(mem0_awvalid),
        .ext_mem_awready(mem0_awready),
        .ext_mem_wdata(mem0_wdata),
        .ext_mem_wstrb(mem0_wstrb),
        .ext_mem_wvalid(mem0_wvalid),
        .ext_mem_wready(mem0_wready),
        .ext_mem_bvalid(mem0_bvalid),
        .ext_mem_bready(mem0_bready),
        .cache_inv_valid(node0_cache_inv_valid),
        .cache_inv_addr(node0_cache_inv_addr),
        .cache_inv_ready(node0_cache_inv_ready)
    );

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(5),
        .PEER_ID(0),
        .ENABLE_GPU(1'b1),
        .PROGRAM_HEX(""),
        .USE_EXTERNAL_MEM(1),
        .UART_ENABLE_CONSOLE_OUTPUT(1),
        .UART_FLUSH_CONSOLE_OUTPUT(1),
        .HART_ID(64'd1),
        .DRAM_BASE(DRAM_BASE),
        .RESET_PC(DRAM_BASE)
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
        .shared_wr_ack(node5_shared_wr_ack),
        .ext_mem_araddr(mem1_araddr),
        .ext_mem_arvalid(mem1_arvalid),
        .ext_mem_arready(mem1_arready),
        .ext_mem_rdata(mem1_rdata),
        .ext_mem_rvalid(mem1_rvalid),
        .ext_mem_rready(mem1_rready),
        .ext_mem_awaddr(mem1_awaddr),
        .ext_mem_awvalid(mem1_awvalid),
        .ext_mem_awready(mem1_awready),
        .ext_mem_wdata(mem1_wdata),
        .ext_mem_wstrb(mem1_wstrb),
        .ext_mem_wvalid(mem1_wvalid),
        .ext_mem_wready(mem1_wready),
        .ext_mem_bvalid(mem1_bvalid),
        .ext_mem_bready(mem1_bready),
        .cache_inv_valid(node5_cache_inv_valid),
        .cache_inv_addr(node5_cache_inv_addr),
        .cache_inv_ready(node5_cache_inv_ready)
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

    initial begin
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

        gpu_msg[0]  = "<";
        gpu_msg[1]  = "L";
        gpu_msg[2]  = "I";
        gpu_msg[3]  = "N";
        gpu_msg[4]  = "U";
        gpu_msg[5]  = "X";
        gpu_msg[6]  = "-";
        gpu_msg[7]  = "G";
        gpu_msg[8]  = "P";
        gpu_msg[9]  = "U";
        gpu_msg[10] = "-";
        gpu_msg[11] = "O";
        gpu_msg[12] = "K";
        gpu_msg[13] = ">";

        sec_msg[0]  = "<";
        sec_msg[1]  = "L";
        sec_msg[2]  = "I";
        sec_msg[3]  = "N";
        sec_msg[4]  = "U";
        sec_msg[5]  = "X";
        sec_msg[6]  = "-";
        sec_msg[7]  = "S";
        sec_msg[8]  = "E";
        sec_msg[9]  = "C";
        sec_msg[10] = "U";
        sec_msg[11] = "R";
        sec_msg[12] = "I";
        sec_msg[13] = "T";
        sec_msg[14] = "Y";
        sec_msg[15] = "-";
        sec_msg[16] = "O";
        sec_msg[17] = "K";
        sec_msg[18] = ">";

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
        smp_msg[19] = "2";
        smp_msg[20] = " ";
        smp_msg[21] = "C";
        smp_msg[22] = "P";
        smp_msg[23] = "U";
        smp_msg[24] = "s";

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
        if (rst_n) begin
            cycle <= cycle + 1;

            if (node0_uart_write)
                process_uart_ch(node0_uart_ch);
            if (node5_uart_write)
                process_uart_ch(node5_uart_ch);

            if (init_seen && gpu_seen && security_seen && smp_seen && user_seen) begin
                $display("\nPASS: Linux SMP boot reached secondary bring-up, user-space SMP pingpong, security driver demo, and GPU demo");
                $display("cycles=%0d node0_pc=0x%016h node5_pc=0x%016h", cycle, u_node0.u_cpu.u_cpu.pc, u_node5.u_cpu.u_cpu.pc);
                $finish;
            end

            if (node0_done || node5_done) begin
                $display("\nFAIL: firmware host status triggered during Linux SMP boot");
                $display("node0_done=%0d pass=%0d status=0x%08h", node0_done, node0_pass, node0_status);
                $display("node5_done=%0d pass=%0d status=0x%08h", node5_done, node5_pass, node5_status);
                $display("cycles=%0d node0_pc=0x%016h node5_pc=0x%016h", cycle, u_node0.u_cpu.u_cpu.pc, u_node5.u_cpu.u_cpu.pc);
                $finish;
            end

            if (cycle >= MAX_CYCLES) begin
                $display("\nTIMEOUT: Linux SMP boot did not reach expected banners");
                $display("init_seen=%0d gpu_seen=%0d security_seen=%0d smp_seen=%0d user_seen=%0d cycles=%0d", init_seen, gpu_seen, security_seen, smp_seen, user_seen, cycle);
                $display("node0_pc=0x%016h priv=%0d satp=0x%016h host=0x%08h", u_node0.u_cpu.u_cpu.pc, u_node0.u_cpu.u_cpu.csr_current_priv, u_node0.u_cpu.u_cpu.csr_satp, node0_status);
                $display("node5_pc=0x%016h priv=%0d satp=0x%016h host=0x%08h", u_node5.u_cpu.u_cpu.pc, u_node5.u_cpu.u_cpu.csr_current_priv, u_node5.u_cpu.u_cpu.csr_satp, node5_status);
                $display("arb=%0d l3_state=%0d invA(v/a/r)= %0d/0x%016h/%0d invB(v/a/r)= %0d/0x%016h/%0d",
                         u_shared_l3.arb_state,
                         u_shared_l3.u_shared_l3.state,
                         node0_cache_inv_valid, node0_cache_inv_addr, node0_cache_inv_ready,
                         node5_cache_inv_valid, node5_cache_inv_addr, node5_cache_inv_ready);
                $display("n0 l2=%0d dcache=%0d ic(ar/r)= %0d/%0d dc(ar/aw/w)= %0d/%0d/%0d mem(ar/aw/w)= %0d/%0d/%0d",
                         u_node0.u_cpu.u_l2cache.state,
                         u_node0.u_cpu.u_dcache.state,
                         u_node0.u_cpu.l2_ic_arvalid,
                         u_node0.u_cpu.l2_ic_rvalid,
                         u_node0.u_cpu.l2_dc_arvalid,
                         u_node0.u_cpu.l2_dc_awvalid,
                         u_node0.u_cpu.l2_dc_wvalid,
                         mem0_arvalid,
                         mem0_awvalid,
                         mem0_wvalid);
                $display("n5 l2=%0d dcache=%0d ic(ar/r)= %0d/%0d dc(ar/aw/w)= %0d/%0d/%0d mem(ar/aw/w)= %0d/%0d/%0d",
                         u_node5.u_cpu.u_l2cache.state,
                         u_node5.u_cpu.u_dcache.state,
                         u_node5.u_cpu.l2_ic_arvalid,
                         u_node5.u_cpu.l2_ic_rvalid,
                         u_node5.u_cpu.l2_dc_arvalid,
                         u_node5.u_cpu.l2_dc_awvalid,
                         u_node5.u_cpu.l2_dc_wvalid,
                         mem1_arvalid,
                         mem1_awvalid,
                         mem1_wvalid);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 Linux SMP boot test ===");
    end
endmodule
