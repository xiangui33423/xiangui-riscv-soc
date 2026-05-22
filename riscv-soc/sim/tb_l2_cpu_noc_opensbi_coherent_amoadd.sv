module tb_l2_cpu_noc_opensbi_coherent_amoadd;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 2_000_000;
    localparam int EXPECT_PACKETS = 1;
    localparam logic [63:0] DRAM_BASE = 64'h0000_0000_8000_0000;
    localparam logic [63:0] INV_BASE  = 64'h0000_0000_000E_0000;
    localparam logic [63:0] INV_SIZE  = 64'h0000_0000_0001_0000;
    localparam int MEM_BYTES = 2 * 1024 * 1024;
    localparam int L3_INDEX_BITS = 10;
    localparam int L3_TAG_BITS   = 50;
    localparam int L3_WAYS       = 8;

    localparam int SLOT_STATE = 0;
    localparam int SLOT_LAST_MSG = 1;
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

    localparam int SHARED_OFF = 'h000e0000;
    localparam int SHARED_PHASE   = SHARED_OFF + 'h00;
    localparam int SHARED_COUNTER = SHARED_OFF + 'h08;
    localparam int SHARED_DONE0   = SHARED_OFF + 'h10;
    localparam int SHARED_DONE1   = SHARED_OFF + 'h18;
    localparam int SHARED_TRIES0  = SHARED_OFF + 'h20;
    localparam int SHARED_TRIES1  = SHARED_OFF + 'h28;
    localparam int SHARED_RESULT  = SHARED_OFF + 'h30;

    localparam logic [31:0] START_MSG = 32'h3001_5aa5;
    localparam logic [31:0] OPAQUE_LO = 32'h4433_2211;
    localparam logic [31:0] OPAQUE_HI = 32'h8877_6655;

    localparam logic [63:0] EXPECT_COUNTER = 64'd512;
    localparam logic [63:0] RESULT_OK      = 64'h0000_0000_414d_4f41;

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
    integer pkt_count = 0;
    integer inv_to_node0_count = 0;
    integer inv_to_node5_count = 0;

    function automatic [63:0] dram_load64(input int byte_addr);
        begin
            dram_load64 = {
                u_mem.mem[byte_addr + 7], u_mem.mem[byte_addr + 6],
                u_mem.mem[byte_addr + 5], u_mem.mem[byte_addr + 4],
                u_mem.mem[byte_addr + 3], u_mem.mem[byte_addr + 2],
                u_mem.mem[byte_addr + 1], u_mem.mem[byte_addr + 0]
            };
        end
    endfunction

    function automatic [127:0] snapshot_load128(input int byte_addr);
        logic [63:0] line_addr;
        logic [L3_INDEX_BITS-1:0] line_index;
        logic [L3_TAG_BITS-1:0]   line_tag;
        logic [127:0]             line_data;
        logic                     hit;
        integer                   way;
        begin
            line_addr  = {60'(byte_addr[31:4]), 4'b0};
            line_index = line_addr[4 + L3_INDEX_BITS - 1 : 4];
            line_tag   = line_addr[63 : 4 + L3_INDEX_BITS];
            line_data  = '0;
            hit        = 1'b0;

            for (way = 0; way < L3_WAYS; way = way + 1) begin
                if (u_shared_l3.u_shared_l3.valid_array[way][line_index] &&
                    (u_shared_l3.u_shared_l3.tag_array[way][line_index] == line_tag)) begin
                    line_data = u_shared_l3.u_shared_l3.data_array[way][line_index];
                    hit = 1'b1;
                end
            end

            if (!hit) begin
                line_data = {
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 15], u_mem.mem[{byte_addr[31:4], 4'h0} + 14],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 13], u_mem.mem[{byte_addr[31:4], 4'h0} + 12],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 11], u_mem.mem[{byte_addr[31:4], 4'h0} + 10],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 9],  u_mem.mem[{byte_addr[31:4], 4'h0} + 8],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 7],  u_mem.mem[{byte_addr[31:4], 4'h0} + 6],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 5],  u_mem.mem[{byte_addr[31:4], 4'h0} + 4],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 3],  u_mem.mem[{byte_addr[31:4], 4'h0} + 2],
                    u_mem.mem[{byte_addr[31:4], 4'h0} + 1],  u_mem.mem[{byte_addr[31:4], 4'h0} + 0]
                };
            end

            snapshot_load128 = line_data;
        end
    endfunction

    function automatic [63:0] coherent_load64(input int byte_addr);
        logic [127:0] line_data;
        begin
            line_data = snapshot_load128(byte_addr);
            coherent_load64 = line_data[(byte_addr[3:0] * 8) +: 64];
        end
    endfunction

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
        .PROGRAM_HEX("software/noc_opensbi_coherent_amoadd.hex")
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
        .PROGRAM_HEX(""),
        .USE_EXTERNAL_MEM(1),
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
        .PROGRAM_HEX(""),
        .USE_EXTERNAL_MEM(1),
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

            if (node0_cache_inv_valid && node0_cache_inv_ready)
                inv_to_node0_count = inv_to_node0_count + 1;
            if (node5_cache_inv_valid && node5_cache_inv_ready)
                inv_to_node5_count = inv_to_node5_count + 1;

            if (node0_done && node5_done) begin
                if (node0_pass && node5_pass &&
                    (pkt_count == EXPECT_PACKETS) &&
                    (u_shared.mem[SLOT_STATE] == 32'd3) &&
                    (u_shared.mem[SLOT_LAST_MSG] == START_MSG) &&
                    (u_shared.mem[SLOT_ERROR] == 32'd0) &&
                    (u_shared.mem[SLOT_START_ADDR_LO] != 32'd0) &&
                    (u_shared.mem[SLOT_START_ADDR_HI] == 32'd0) &&
                    (u_shared.mem[SLOT_START_ADDR_LO] == u_shared.mem[SLOT_OBS_START_ADDR_LO]) &&
                    (u_shared.mem[SLOT_START_ADDR_HI] == u_shared.mem[SLOT_OBS_START_ADDR_HI]) &&
                    (u_shared.mem[SLOT_OPAQUE_LO] == OPAQUE_LO) &&
                    (u_shared.mem[SLOT_OPAQUE_HI] == OPAQUE_HI) &&
                    (u_shared.mem[SLOT_OBS_OPAQUE_LO] == OPAQUE_LO) &&
                    (u_shared.mem[SLOT_OBS_OPAQUE_HI] == OPAQUE_HI) &&
                    (u_shared.mem[SLOT_TARGET_HART] == 32'd1) &&
                    (coherent_load64(SHARED_PHASE) == 64'd2) &&
                    (coherent_load64(SHARED_COUNTER) == EXPECT_COUNTER) &&
                    (coherent_load64(SHARED_DONE0) == 64'd1) &&
                    (coherent_load64(SHARED_DONE1) == 64'd1) &&
                    (coherent_load64(SHARED_TRIES0) >= 64'd256) &&
                    (coherent_load64(SHARED_TRIES1) >= 64'd256) &&
                    (coherent_load64(SHARED_RESULT) == RESULT_OK)) begin
                    $display("\nPASS: OpenSBI-like coherent AMOADD dual-hart workload completed");
                    $display("node0_status=0x%08h node5_status=0x%08h packets=%0d cycles=%0d inv0=%0d inv5=%0d",
                             node0_status, node5_status, pkt_count, cycle,
                             inv_to_node0_count, inv_to_node5_count);
                end else begin
                    $display("\nFAIL: OpenSBI-like coherent AMOADD dual-hart workload mismatch");
                    $display("node0_done=%0d pass=%0d status=0x%08h", node0_done, node0_pass, node0_status);
                    $display("node5_done=%0d pass=%0d status=0x%08h", node5_done, node5_pass, node5_status);
                    $display("packets=%0d expected=%0d state=%0d last_msg=0x%08h error=0x%08h",
                             pkt_count, EXPECT_PACKETS,
                             u_shared.mem[SLOT_STATE], u_shared.mem[SLOT_LAST_MSG], u_shared.mem[SLOT_ERROR]);
                    $display("coh phase=%0d counter=0x%016h tries0=%0d tries1=%0d result=0x%016h done0=%0d done1=%0d inv0=%0d inv5=%0d",
                             coherent_load64(SHARED_PHASE), coherent_load64(SHARED_COUNTER),
                             coherent_load64(SHARED_TRIES0), coherent_load64(SHARED_TRIES1),
                             coherent_load64(SHARED_RESULT),
                             coherent_load64(SHARED_DONE0), coherent_load64(SHARED_DONE1),
                             inv_to_node0_count, inv_to_node5_count);
                end
                $finish;
            end

            if (cycle == MAX_CYCLES) begin
                $display("\nTIMEOUT: OpenSBI-like coherent AMOADD dual-hart workload node0_done=%0d node5_done=%0d packets=%0d",
                         node0_done, node5_done, pkt_count);
                $display("node0_status=0x%08h node5_status=0x%08h", node0_status, node5_status);
                $display("state=%0d last_msg=0x%08h error=0x%08h",
                         u_shared.mem[SLOT_STATE], u_shared.mem[SLOT_LAST_MSG], u_shared.mem[SLOT_ERROR]);
                $display("coh phase=%0d counter=0x%016h tries0=%0d tries1=%0d result=0x%016h done0=%0d done1=%0d",
                         coherent_load64(SHARED_PHASE), coherent_load64(SHARED_COUNTER),
                         coherent_load64(SHARED_TRIES0), coherent_load64(SHARED_TRIES1),
                         coherent_load64(SHARED_RESULT),
                         coherent_load64(SHARED_DONE0), coherent_load64(SHARED_DONE1));
                $display("dram phase=%0d counter=0x%016h tries0=%0d tries1=%0d result=0x%016h done0=%0d done1=%0d",
                         dram_load64(SHARED_PHASE), dram_load64(SHARED_COUNTER),
                         dram_load64(SHARED_TRIES0), dram_load64(SHARED_TRIES1),
                         dram_load64(SHARED_RESULT),
                         dram_load64(SHARED_DONE0), dram_load64(SHARED_DONE1));
                $display("node0_pc=0x%016h node5_pc=0x%016h", u_node0.u_cpu.u_cpu.pc, u_node5.u_cpu.u_cpu.pc);
                $display("node0_lsu state=%0d busy=%0d atomic_active=%0d atomic_kind=%0d awvalid=%0d awready=%0d bvalid=%0d bready=%0d res_valid=%0d res_addr=0x%016h excl_lost=%0d",
                         u_node0.u_cpu.u_cpu.u_lsu.state,
                         u_node0.u_cpu.u_cpu.u_lsu.busy,
                         u_node0.u_cpu.u_cpu.u_lsu.atomic_active,
                         u_node0.u_cpu.u_cpu.u_lsu.atomic_kind,
                         u_node0.u_cpu.core_dmem_awvalid,
                         u_node0.u_cpu.core_dmem_awready,
                         u_node0.u_cpu.core_dmem_bvalid,
                         u_node0.u_cpu.core_dmem_bready,
                         u_node0.u_cpu.u_cpu.u_lsu.reservation_valid,
                         u_node0.u_cpu.u_cpu.u_lsu.reservation_addr,
                         u_node0.u_cpu.u_cpu.u_lsu.exclusive_lost_reg);
                $display("node0_dcache state=%0d req_addr=0x%016h req_is_sc=%0d mem_aw_is_sc=%0d mem_awvalid=%0d mem_awready=%0d mem_bvalid=%0d",
                         u_node0.u_cpu.u_dcache.state,
                         u_node0.u_cpu.u_dcache.req_addr_reg,
                         u_node0.u_cpu.u_dcache.req_is_sc_reg,
                         u_node0.u_cpu.l2_dc_aw_is_sc,
                         u_node0.u_cpu.l2_dc_awvalid,
                         u_node0.u_cpu.l2_dc_awready,
                         u_node0.u_cpu.l2_dc_bvalid);
                $display("node0_l2 state=%0d req_kind=%0d req_addr=0x%016h req_is_sc=%0d sc_cancel=%0d inv0=%0d inv5=%0d",
                         u_node0.u_cpu.u_l2cache.state,
                         u_node0.u_cpu.u_l2cache.req_kind,
                         u_node0.u_cpu.u_l2cache.req_addr_reg,
                         u_node0.u_cpu.u_l2cache.req_is_sc_reg,
                         u_node0.u_cpu.u_l2cache.sc_cancel_reg,
                         inv_to_node0_count, inv_to_node5_count);
                $display("node5_lsu state=%0d busy=%0d atomic_active=%0d atomic_kind=%0d awvalid=%0d awready=%0d bvalid=%0d bready=%0d res_valid=%0d res_addr=0x%016h excl_lost=%0d",
                         u_node5.u_cpu.u_cpu.u_lsu.state,
                         u_node5.u_cpu.u_cpu.u_lsu.busy,
                         u_node5.u_cpu.u_cpu.u_lsu.atomic_active,
                         u_node5.u_cpu.u_cpu.u_lsu.atomic_kind,
                         u_node5.u_cpu.core_dmem_awvalid,
                         u_node5.u_cpu.core_dmem_awready,
                         u_node5.u_cpu.core_dmem_bvalid,
                         u_node5.u_cpu.core_dmem_bready,
                         u_node5.u_cpu.u_cpu.u_lsu.reservation_valid,
                         u_node5.u_cpu.u_cpu.u_lsu.reservation_addr,
                         u_node5.u_cpu.u_cpu.u_lsu.exclusive_lost_reg);
                $display("node5_dcache state=%0d req_addr=0x%016h req_is_sc=%0d mem_aw_is_sc=%0d mem_awvalid=%0d mem_awready=%0d mem_bvalid=%0d",
                         u_node5.u_cpu.u_dcache.state,
                         u_node5.u_cpu.u_dcache.req_addr_reg,
                         u_node5.u_cpu.u_dcache.req_is_sc_reg,
                         u_node5.u_cpu.l2_dc_aw_is_sc,
                         u_node5.u_cpu.l2_dc_awvalid,
                         u_node5.u_cpu.l2_dc_awready,
                         u_node5.u_cpu.l2_dc_bvalid);
                $display("node5_l2 state=%0d req_kind=%0d req_addr=0x%016h req_is_sc=%0d sc_cancel=%0d",
                         u_node5.u_cpu.u_l2cache.state,
                         u_node5.u_cpu.u_l2cache.req_kind,
                         u_node5.u_cpu.u_l2cache.req_addr_reg,
                         u_node5.u_cpu.u_l2cache.req_is_sc_reg,
                         u_node5.u_cpu.u_l2cache.sc_cancel_reg);
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 CPU OpenSBI-like coherent AMOADD dual-hart workload ===");
        $display("Active nodes: primary=0(hart0) secondary=5(hart1)");
    end
endmodule
