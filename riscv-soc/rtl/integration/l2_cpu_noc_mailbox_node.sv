module l2_cpu_noc_mailbox_node
    import noc_pkg::*;
#(
    parameter int NODE_ID   = 0,
    parameter int PEER_ID   = 1,
    parameter int MEM_BYTES = 64 * 1024,
    parameter string PROGRAM_HEX = "",
    parameter bit USE_EXTERNAL_MEM = 0,
    parameter bit ENABLE_GPU = 1'b0,
    parameter bit UART_ENABLE_CONSOLE_OUTPUT = 1'b1,
    parameter bit UART_FLUSH_CONSOLE_OUTPUT  = 1'b1,
    parameter logic [63:0] TIMER_MTIME_STEP  = 64'd1,
    parameter int L1_ICACHE_SIZE_BYTES = 4096,
    parameter int L1_DCACHE_SIZE_BYTES = 4096,
    parameter int L2_CACHE_SIZE_BYTES  = 32768,
    parameter int L2_CACHE_WAYS        = 4,
    parameter logic [63:0] HART_ID = 64'h0,
    parameter logic [63:0] DRAM_BASE = 64'h0,
    parameter logic [63:0] RESET_PC  = 64'h0
)(
    input  logic clk,
    input  logic rst_n,

    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd,

    output logic done,
    output logic pass,
    output logic [31:0] host_status,

    output logic        shared_rd_req,
    output logic [31:0] shared_rd_addr,
    input  logic [31:0] shared_rd_data,
    input  logic        shared_rd_ack,
    output logic        shared_wr_req,
    output logic [31:0] shared_wr_addr,
    output logic [31:0] shared_wr_data,
    input  logic        shared_wr_ack,

    output logic [63:0]  ext_mem_araddr,
    output logic         ext_mem_arvalid,
    input  logic         ext_mem_arready,
    input  logic [127:0] ext_mem_rdata,
    input  logic         ext_mem_rvalid,
    output logic         ext_mem_rready,
    output logic [63:0]  ext_mem_awaddr,
    output logic         ext_mem_awvalid,
    input  logic         ext_mem_awready,
    output logic [127:0] ext_mem_wdata,
    output logic [15:0]  ext_mem_wstrb,
    output logic         ext_mem_wvalid,
    input  logic         ext_mem_wready,
    input  logic         ext_mem_bvalid,
    output logic         ext_mem_bready,

    input  logic         cache_inv_valid,
    input  logic [63:0]  cache_inv_addr,
    output logic         cache_inv_ready
);

    localparam int MEM_WORDS = MEM_BYTES / 4;
    localparam [63:0] MMIO_BASE = 64'h0000_0000_6000_0000;
    localparam [63:0] SHARED_BASE = 64'h0000_0000_6003_0000;

    localparam [3:0] NODE_X = NODE_ID % 4;
    localparam [3:0] NODE_Y = NODE_ID / 4;
    localparam [3:0] PEER_X = PEER_ID % 4;
    localparam [3:0] PEER_Y = PEER_ID / 4;

    logic [63:0]  mem_araddr, mem_awaddr;
    logic [127:0] mem_rdata, mem_wdata;
    logic [15:0]  mem_wstrb;
    logic         mem_arvalid, mem_arready, mem_rvalid, mem_rready;
    logic         mem_awvalid, mem_awready, mem_wvalid, mem_wready, mem_bvalid, mem_bready;

    logic         mem_main_arready, mem_main_rvalid, mem_main_awready, mem_main_wready, mem_main_bvalid;
    logic [127:0] mem_main_rdata;
    logic [1:0]   mem_main_rresp, mem_main_bresp;
    logic         mem_back_arready, mem_back_rvalid, mem_back_awready, mem_back_wready, mem_back_bvalid;
    logic [127:0] mem_back_rdata;
    logic [1:0]   mem_back_rresp, mem_back_bresp;
    logic         mem_local_arready, mem_local_rvalid, mem_local_awready, mem_local_wready, mem_local_bvalid;
    logic [127:0] mem_local_rdata;
    logic [1:0]   mem_local_rresp, mem_local_bresp;

    logic         mmio_read_pending;
    logic         mmio_rvalid_reg;
    logic [127:0] mmio_rdata_reg;

    logic         mmio_write_pending;
    logic         mmio_bvalid_reg;
    logic [63:0]  mmio_write_addr;
    logic         cache_inv_valid_s;
    logic [63:0]  cache_inv_addr_s;
    logic         gpu_cache_inv_valid_s;
    logic [63:0]  gpu_cache_inv_addr_s;
    logic         gpu_cache_inv_ready_s;
    logic         cpu_cache_inv_valid;
    logic [63:0]  cpu_cache_inv_addr;
    logic         cpu_cache_inv_ready;

    logic [31:0]  mmio_rd_data;
    logic         mmio_rd_ack;
    logic         mmio_wr_ack;
    logic [31:0]  local_mmio_rd_data;
    logic         local_mmio_rd_ack;
    logic         local_mmio_wr_ack;
    logic         mailbox_irq;
    logic         plic_irq;
    logic         timer_irq;
    logic         software_irq;
    logic         host_done_w;
    logic [31:0]  host_status_w;
    logic [63:0]  gpu_mem_araddr_s, gpu_mem_awaddr_s;
    logic [127:0] gpu_mem_rdata_s, gpu_mem_wdata_s;
    logic [15:0]  gpu_mem_wstrb_s;
    logic         gpu_mem_arvalid_s, gpu_mem_arready_s, gpu_mem_rvalid_s, gpu_mem_rready_s;
    logic         gpu_mem_awvalid_s, gpu_mem_awready_s, gpu_mem_wvalid_s, gpu_mem_wready_s, gpu_mem_bvalid_s, gpu_mem_bready_s;

    logic [7:0]   init_mem [0:MEM_BYTES-1];
    logic [63:0]  main_mem_araddr;
    logic [63:0]  main_mem_awaddr;
    logic [31:0]  main_mem_araddr_local;
    logic [31:0]  main_mem_awaddr_local;
    logic [127:0] main_mem_wdata;
    logic [15:0]  main_mem_wstrb;
    logic         main_mem_arvalid;
    logic         main_mem_rready;
    logic         main_mem_awvalid;
    logic         main_mem_wvalid;
    logic         main_mem_bready;
    integer i;

    typedef enum logic [2:0] {
        MEM_ARB_IDLE,
        MEM_ARB_CPU_R,
        MEM_ARB_CPU_W,
        MEM_ARB_GPU_R,
        MEM_ARB_GPU_W
    } mem_arb_state_t;

    mem_arb_state_t mem_arb_state;

    function automatic logic is_mmio(input [63:0] addr);
        begin
            is_mmio = (addr[31:24] == 8'h60);
        end
    endfunction

    function automatic logic is_shared_mmio(input [63:0] addr);
        begin
            is_shared_mmio = (addr >= SHARED_BASE) && (addr < (SHARED_BASE + 64'h100));
        end
    endfunction

    function automatic [127:0] mmio_pack_read(input [63:0] addr, input [31:0] data);
        begin
            mmio_pack_read = (128'(data) << (addr[3:0] * 8));
        end
    endfunction

    function automatic [31:0] mmio_extract_word(input [63:0] addr, input [127:0] data);
        begin
            mmio_extract_word = (data >> (addr[3:0] * 8));
        end
    endfunction

    wire mmio_write_selected  = mmio_write_pending || (mem_awvalid && is_mmio(mem_awaddr));
    wire mmio_read_fire       = !mmio_read_pending  && mem_arvalid && is_mmio(mem_araddr);
    wire mmio_read_accept     = mmio_read_fire && mmio_rd_ack;
    wire mmio_write_addr_fire = !mmio_write_pending && mem_awvalid && is_mmio(mem_awaddr);
    wire mmio_write_data_fire = mmio_write_pending && mem_wvalid;
    wire mmio_write_accept    = mmio_write_data_fire && mmio_wr_ack;
    wire local_mmio_read_fire = mmio_read_fire && !is_shared_mmio(mem_araddr);
    wire shared_mmio_read_fire = mmio_read_fire && is_shared_mmio(mem_araddr);
    wire local_mmio_write_fire = mmio_write_data_fire && !is_shared_mmio(mmio_write_addr);
    wire shared_mmio_write_fire = mmio_write_data_fire && is_shared_mmio(mmio_write_addr);
    wire cpu_mem_read_req  = mem_arvalid && !is_mmio(mem_araddr);
    wire cpu_mem_write_req = mem_awvalid && !mmio_write_selected;

    assign shared_rd_req   = shared_mmio_read_fire;
    assign shared_rd_addr  = mem_araddr[31:0];
    assign shared_wr_req   = shared_mmio_write_fire;
    assign shared_wr_addr  = mmio_write_addr[31:0];
    assign shared_wr_data  = mmio_extract_word(mmio_write_addr, mem_wdata);
    assign mmio_rd_data    = shared_mmio_read_fire ? shared_rd_data : local_mmio_rd_data;
    assign mmio_rd_ack     = shared_mmio_read_fire ? shared_rd_ack : local_mmio_rd_ack;
    assign mmio_wr_ack     = shared_mmio_write_fire ? shared_wr_ack : local_mmio_wr_ack;
    assign ext_mem_araddr  = main_mem_araddr - DRAM_BASE;
    assign ext_mem_arvalid = USE_EXTERNAL_MEM ? main_mem_arvalid : 1'b0;
    assign ext_mem_rready  = USE_EXTERNAL_MEM ? main_mem_rready : 1'b0;
    assign ext_mem_awaddr  = main_mem_awaddr - DRAM_BASE;
    assign ext_mem_awvalid = USE_EXTERNAL_MEM ? main_mem_awvalid : 1'b0;
    assign ext_mem_wdata   = main_mem_wdata;
    assign ext_mem_wstrb   = main_mem_wstrb;
    assign ext_mem_wvalid  = USE_EXTERNAL_MEM ? main_mem_wvalid : 1'b0;
    assign ext_mem_bready  = USE_EXTERNAL_MEM ? main_mem_bready : 1'b0;

    assign mem_back_arready = USE_EXTERNAL_MEM ? ext_mem_arready : mem_local_arready;
    assign mem_back_rvalid  = USE_EXTERNAL_MEM ? ext_mem_rvalid  : mem_local_rvalid;
    assign mem_back_rdata   = USE_EXTERNAL_MEM ? ext_mem_rdata   : mem_local_rdata;
    assign mem_back_awready = USE_EXTERNAL_MEM ? ext_mem_awready : mem_local_awready;
    assign mem_back_wready  = USE_EXTERNAL_MEM ? ext_mem_wready  : mem_local_wready;
    assign mem_back_bvalid  = USE_EXTERNAL_MEM ? ext_mem_bvalid  : mem_local_bvalid;
    assign mem_back_rresp   = USE_EXTERNAL_MEM ? 2'b00 : mem_local_rresp;
    assign mem_back_bresp   = USE_EXTERNAL_MEM ? 2'b00 : mem_local_bresp;
    assign main_mem_araddr_local = main_mem_araddr - DRAM_BASE;
    assign main_mem_awaddr_local = main_mem_awaddr - DRAM_BASE;

    always_comb begin
        main_mem_araddr  = 64'h0;
        main_mem_arvalid = 1'b0;
        main_mem_rready  = 1'b0;
        main_mem_awaddr  = 64'h0;
        main_mem_awvalid = 1'b0;
        main_mem_wdata   = 128'h0;
        main_mem_wstrb   = 16'h0;
        main_mem_wvalid  = 1'b0;
        main_mem_bready  = 1'b0;

        mem_main_arready = 1'b0;
        mem_main_rvalid  = 1'b0;
        mem_main_rdata   = 128'h0;
        mem_main_awready = 1'b0;
        mem_main_wready  = 1'b0;
        mem_main_bvalid  = 1'b0;
        mem_main_rresp   = 2'b00;
        mem_main_bresp   = 2'b00;

        gpu_mem_arready_s = 1'b0;
        gpu_mem_rvalid_s  = 1'b0;
        gpu_mem_rdata_s   = 128'h0;
        gpu_mem_awready_s = 1'b0;
        gpu_mem_wready_s  = 1'b0;
        gpu_mem_bvalid_s  = 1'b0;

        case (mem_arb_state)
            MEM_ARB_CPU_R: begin
                main_mem_araddr  = mem_araddr;
                main_mem_arvalid = mem_arvalid;
                main_mem_rready  = mem_rready;
                mem_main_arready = mem_back_arready;
                mem_main_rvalid  = mem_back_rvalid;
                mem_main_rdata   = mem_back_rdata;
                mem_main_rresp   = mem_back_rresp;
            end

            MEM_ARB_CPU_W: begin
                main_mem_awaddr  = mem_awaddr;
                main_mem_awvalid = mem_awvalid;
                main_mem_wdata   = mem_wdata;
                main_mem_wstrb   = mem_wstrb;
                main_mem_wvalid  = mem_wvalid;
                main_mem_bready  = mem_bready;
                mem_main_awready = mem_back_awready;
                mem_main_wready  = mem_back_wready;
                mem_main_bvalid  = mem_back_bvalid;
                mem_main_bresp   = mem_back_bresp;
            end

            MEM_ARB_GPU_R: begin
                main_mem_araddr   = gpu_mem_araddr_s;
                main_mem_arvalid  = gpu_mem_arvalid_s;
                main_mem_rready   = gpu_mem_rready_s;
                gpu_mem_arready_s = mem_back_arready;
                gpu_mem_rvalid_s  = mem_back_rvalid;
                gpu_mem_rdata_s   = mem_back_rdata;
            end

            MEM_ARB_GPU_W: begin
                main_mem_awaddr   = gpu_mem_awaddr_s;
                main_mem_awvalid  = gpu_mem_awvalid_s;
                main_mem_wdata    = gpu_mem_wdata_s;
                main_mem_wstrb    = gpu_mem_wstrb_s;
                main_mem_wvalid   = gpu_mem_wvalid_s;
                main_mem_bready   = gpu_mem_bready_s;
                gpu_mem_awready_s = mem_back_awready;
                gpu_mem_wready_s  = mem_back_wready;
                gpu_mem_bvalid_s  = mem_back_bvalid;
            end

            default: begin
            end
        endcase
    end

    mmio_noc_subsystem #(
        .NODE_ADDR    ({NODE_Y, NODE_X}),
        .RESET_TX_DEST({PEER_Y, PEER_X}),
        .ENABLE_GPU(ENABLE_GPU),
        .UART_ENABLE_CONSOLE_OUTPUT(UART_ENABLE_CONSOLE_OUTPUT),
        .UART_FLUSH_CONSOLE_OUTPUT(UART_FLUSH_CONSOLE_OUTPUT),
        .TIMER_MTIME_STEP(TIMER_MTIME_STEP)
    ) u_mmio (
        .clk(clk),
        .rst_n(rst_n),
        .rd_req(local_mmio_read_fire),
        .rd_addr(mem_araddr[31:0]),
        .rd_data(local_mmio_rd_data),
        .rd_ack(local_mmio_rd_ack),
        .wr_req(local_mmio_write_fire),
        .wr_addr(mmio_write_addr[31:0]),
        .wr_data(mmio_extract_word(mmio_write_addr, mem_wdata)),
        .wr_ack(local_mmio_wr_ack),
        .host_done(host_done_w),
        .host_status(host_status_w),
        .mailbox_irq(mailbox_irq),
        .external_irq(plic_irq),
        .timer_irq(timer_irq),
        .software_irq(software_irq),
        .gpu_mem_araddr(gpu_mem_araddr_s),
        .gpu_mem_arvalid(gpu_mem_arvalid_s),
        .gpu_mem_arready(gpu_mem_arready_s),
        .gpu_mem_rdata(gpu_mem_rdata_s),
        .gpu_mem_rvalid(gpu_mem_rvalid_s),
        .gpu_mem_rready(gpu_mem_rready_s),
        .gpu_mem_awaddr(gpu_mem_awaddr_s),
        .gpu_mem_awvalid(gpu_mem_awvalid_s),
        .gpu_mem_awready(gpu_mem_awready_s),
        .gpu_mem_wdata(gpu_mem_wdata_s),
        .gpu_mem_wstrb(gpu_mem_wstrb_s),
        .gpu_mem_wvalid(gpu_mem_wvalid_s),
        .gpu_mem_wready(gpu_mem_wready_s),
        .gpu_mem_bvalid(gpu_mem_bvalid_s),
        .gpu_mem_bready(gpu_mem_bready_s),
        .gpu_cache_inv_valid(gpu_cache_inv_valid_s),
        .gpu_cache_inv_addr(gpu_cache_inv_addr_s),
        .gpu_cache_inv_ready(gpu_cache_inv_ready_s),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd)
    );

    assign done        = host_done_w;
    assign host_status = host_status_w;
    assign pass        = (host_status_w == 32'h1);
    assign cache_inv_valid_s = (cache_inv_valid === 1'b1);
    assign cache_inv_addr_s  = cache_inv_valid_s ? cache_inv_addr : 64'h0;
    assign cpu_cache_inv_valid = gpu_cache_inv_valid_s ? 1'b1 : cache_inv_valid_s;
    assign cpu_cache_inv_addr  = gpu_cache_inv_valid_s ? gpu_cache_inv_addr_s : cache_inv_addr_s;
    assign gpu_cache_inv_ready_s = gpu_cache_inv_valid_s && cpu_cache_inv_ready;
    assign cache_inv_ready = (!gpu_cache_inv_valid_s) && cpu_cache_inv_ready;

    assign mem_arready = is_mmio(mem_araddr) ? !mmio_read_pending : mem_main_arready;
    assign mem_rvalid  = mmio_read_pending ? mmio_rvalid_reg : mem_main_rvalid;
    assign mem_rdata   = mmio_read_pending ? mmio_rdata_reg  : mem_main_rdata;

    assign mem_awready = is_mmio(mem_awaddr) ? !mmio_write_pending : mem_main_awready;
    assign mem_wready  = mmio_write_pending ? mmio_wr_ack : (mmio_write_selected ? 1'b0 : mem_main_wready);
    assign mem_bvalid  = mmio_write_pending ? mmio_bvalid_reg : mem_main_bvalid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_arb_state <= MEM_ARB_IDLE;
        end else begin
            case (mem_arb_state)
                MEM_ARB_IDLE: begin
                    if (cpu_mem_read_req)
                        mem_arb_state <= MEM_ARB_CPU_R;
                    else if (cpu_mem_write_req)
                        mem_arb_state <= MEM_ARB_CPU_W;
                    else if (gpu_mem_arvalid_s)
                        mem_arb_state <= MEM_ARB_GPU_R;
                    else if (gpu_mem_awvalid_s)
                        mem_arb_state <= MEM_ARB_GPU_W;
                end

                MEM_ARB_CPU_R: begin
                    if (mem_back_rvalid && mem_rready)
                        mem_arb_state <= MEM_ARB_IDLE;
                end

                MEM_ARB_CPU_W: begin
                    if (mem_back_bvalid && mem_bready)
                        mem_arb_state <= MEM_ARB_IDLE;
                end

                MEM_ARB_GPU_R: begin
                    if (mem_back_rvalid && gpu_mem_rready_s)
                        mem_arb_state <= MEM_ARB_IDLE;
                end

                MEM_ARB_GPU_W: begin
                    if (mem_back_bvalid && gpu_mem_bready_s)
                        mem_arb_state <= MEM_ARB_IDLE;
                end

                default: begin
                    mem_arb_state <= MEM_ARB_IDLE;
                end
            endcase
        end
    end

    rv64_superscalar_6stage_cached_perf #(
        .RESET_PC(RESET_PC),
        .HART_ID(HART_ID),
        .ICACHE_SIZE_BYTES(L1_ICACHE_SIZE_BYTES),
        .DCACHE_SIZE_BYTES(L1_DCACHE_SIZE_BYTES),
        .L2_CACHE_SIZE_BYTES(L2_CACHE_SIZE_BYTES),
        .L2_CACHE_WAYS(L2_CACHE_WAYS)
    ) u_cpu (
        .clk(clk),
        .rst_n(rst_n),
`ifdef RV64_ENABLE_EXTERNAL_IRQ
        .external_irq(plic_irq),
        .timer_irq(timer_irq),
        .software_irq(software_irq),
`endif
        .cache_inv_valid(cpu_cache_inv_valid),
        .cache_inv_addr(cpu_cache_inv_addr),
        .cache_inv_ready(cpu_cache_inv_ready),
        .mem_araddr(mem_araddr),
        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_rdata(mem_rdata),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_awaddr(mem_awaddr),
        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_bvalid(mem_bvalid),
        .mem_bready(mem_bready)
    );

    generate
        if (!USE_EXTERNAL_MEM) begin : gen_local_mem
            axi_memory_latency #(
                .MEM_SIZE      (MEM_WORDS),
                .CLK_PERIOD_NS (10),
                .T_CL_NS       (14),
                .T_RCD_NS      (14),
                .T_RP_NS       (14),
                .T_RAS_NS      (35),
                .T_WR_NS       (15),
                .T_CTRL_NS     (30)
            ) main_mem (
                .clk(clk),
                .rst_n(rst_n),
                .axi_araddr (main_mem_araddr_local),
                .axi_arprot (3'b000),
                .axi_arvalid(main_mem_arvalid),
                .axi_arready(mem_local_arready),
                .axi_rdata  (mem_local_rdata),
                .axi_rresp  (mem_local_rresp),
                .axi_rvalid (mem_local_rvalid),
                .axi_rready (main_mem_rready),
                .axi_awaddr (main_mem_awaddr_local),
                .axi_awprot (3'b000),
                .axi_awvalid(main_mem_awvalid),
                .axi_awready(mem_local_awready),
                .axi_wdata  (main_mem_wdata),
                .axi_wstrb  (main_mem_wstrb),
                .axi_wvalid (main_mem_wvalid),
                .axi_wready (mem_local_wready),
                .axi_bresp  (mem_local_bresp),
                .axi_bvalid (mem_local_bvalid),
                .axi_bready (main_mem_bready)
            );
        end else begin : gen_no_local_mem
            assign mem_local_arready = 1'b0;
            assign mem_local_rvalid  = 1'b0;
            assign mem_local_awready = 1'b0;
            assign mem_local_wready  = 1'b0;
            assign mem_local_bvalid  = 1'b0;
            assign mem_local_rdata   = '0;
            assign mem_local_rresp   = 2'b00;
            assign mem_local_bresp   = 2'b00;
        end
    endgenerate

    generate
        if (!USE_EXTERNAL_MEM) begin : gen_init_local_mem
            initial begin
                for (i = 0; i < MEM_BYTES; i = i + 1)
                    init_mem[i] = 8'h00;

                if (PROGRAM_HEX != "")
                    $readmemh(PROGRAM_HEX, init_mem);
                else if (NODE_ID == 0)
                    $readmemh("software/noc_mailbox_core0.hex", init_mem);
                else if (NODE_ID == 5)
                    $readmemh("software/noc_mailbox_core1.hex", init_mem);

                for (i = 0; i < MEM_WORDS; i = i + 1)
                    gen_local_mem.main_mem.mem[i] = {init_mem[i*4 + 3], init_mem[i*4 + 2], init_mem[i*4 + 1], init_mem[i*4 + 0]};
            end
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mmio_read_pending  <= 1'b0;
            mmio_rvalid_reg    <= 1'b0;
            mmio_rdata_reg     <= '0;
            mmio_write_pending <= 1'b0;
            mmio_bvalid_reg    <= 1'b0;
            mmio_write_addr    <= MMIO_BASE;
        end else begin
            if (mmio_read_accept) begin
                mmio_read_pending <= 1'b1;
                mmio_rvalid_reg   <= 1'b1;
                mmio_rdata_reg    <= mmio_pack_read(mem_araddr, mmio_rd_data);
            end else if (mmio_read_pending && mmio_rvalid_reg && mem_rready) begin
                mmio_read_pending <= 1'b0;
                mmio_rvalid_reg   <= 1'b0;
            end

            if (mmio_write_addr_fire) begin
                mmio_write_pending <= 1'b1;
                mmio_write_addr    <= mem_awaddr;
            end

            if (mmio_write_accept && !mmio_bvalid_reg) begin
                mmio_bvalid_reg <= 1'b1;
            end else if (mmio_write_pending && mmio_bvalid_reg && mem_bready) begin
                mmio_bvalid_reg    <= 1'b0;
                mmio_write_pending <= 1'b0;
            end
        end
    end

endmodule
