// ============================================================================
// GPU MMIO Wrapper
// ----------------------------------------------------------------------------
// Exposes gpu_top through a tiny MMIO register file so Linux user-space can
// discover and exercise the GPU via /dev/mem without going through the NoC
// mailbox path.
//
// Register map (32-bit words):
//   0x00 CMD        [3:0]  = gpu_pkg::gpu_cmd_e (write to issue command)
//   0x04 DATA       [31:0] = command payload / argument
//   0x08 STATUS     [0]    = idle
//                  [1]    = busy
//                  [31:16]= raw gpu status low halfword (pc / state summary)
//   0x0c ID         = 0x47505531 ("GPU1")
//   0x10 LAUNCHES   = number of launch commands observed
//   0x14 RAWSTATUS  = raw gpu_top status bus
//   0x18 CONTROL    [0] = soft reset pulse
// ============================================================================

module gpu_mmio
    import noc_pkg::*;
    import gpu_pkg::*;
#(
    parameter logic [7:0] NODE_ID = 8'h10
)(
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack,

    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready,

    output logic         cache_inv_valid,
    output logic [63:0]  cache_inv_addr,
    input  logic         cache_inv_ready
);

    localparam logic [31:0] GPU_MMIO_ID = 32'h4750_5531;
    localparam logic [7:0] REG_CMD       = 8'h00;
    localparam logic [7:0] REG_DATA      = 8'h04;
    localparam logic [7:0] REG_STATUS    = 8'h08;
    localparam logic [7:0] REG_ID        = 8'h0c;
    localparam logic [7:0] REG_LAUNCHES  = 8'h10;
    localparam logic [7:0] REG_RAWSTATUS = 8'h14;
    localparam logic [7:0] REG_CONTROL   = 8'h18;
    localparam logic [7:0] REG_DMA_SRC   = 8'h20;
    localparam logic [7:0] REG_DMA_DST   = 8'h24;
    localparam logic [7:0] REG_DMA_WORDS = 8'h28;
    localparam logic [7:0] REG_DMA_CTRL  = 8'h2c;
    localparam logic [7:0] REG_DMA_STATUS= 8'h30;
    localparam logic [31:0] CTRL_SOFT_RESET = 32'h0000_0001;
    localparam logic [31:0] DMA_CTRL_START_COPY = 32'h0000_0001;

    channel_fwd_t noc_tx_unused;
    channel_bwd_t noc_tx_bwd_tieoff;
    channel_fwd_t noc_rx_tieoff;
    channel_bwd_t noc_rx_bwd_unused;

    gpu_cmd_e    mmio_cmd;
    logic [31:0] mmio_cmd_data;
    logic        mmio_cmd_valid;
    logic [31:0] raw_status;
    logic        gpu_busy;
    logic [31:0] data_shadow;
    logic [31:0] launch_count;
    logic [3:0]  last_cmd;
    logic        gpu_soft_reset_pulse;
    logic [31:0] dma_src_cfg;
    logic [31:0] dma_dst_cfg;
    logic [31:0] dma_words_cfg;
    logic [31:0] dma_src_cur;
    logic [31:0] dma_dst_cur;
    logic [31:0] dma_words_left;
    logic [31:0] dma_word_buf;
    logic [31:0] dma_inv_addr_reg;
    logic        dma_busy;
    logic        device_busy;
    logic        dma_path_active;
    logic [127:0] dma_wdata_line;
    logic [15:0]  dma_wstrb_line;
    logic [63:0]  gpu_mem_araddr;
    logic         gpu_mem_arvalid;
    logic         gpu_mem_arready;
    logic [127:0] gpu_mem_rdata;
    logic         gpu_mem_rvalid;
    logic         gpu_mem_rready;
    logic [63:0]  gpu_mem_awaddr;
    logic         gpu_mem_awvalid;
    logic         gpu_mem_awready;
    logic [127:0] gpu_mem_wdata;
    logic [15:0]  gpu_mem_wstrb;
    logic         gpu_mem_wvalid;
    logic         gpu_mem_wready;
    logic         gpu_mem_bvalid;
    logic         gpu_mem_bready;
    logic         gpu_cache_inv_valid;
    logic [63:0]  gpu_cache_inv_addr;
    logic         gpu_cache_inv_ready;

    typedef enum logic [2:0] {
        DMA_IDLE,
        DMA_R_REQ,
        DMA_R_WAIT,
        DMA_W_AW,
        DMA_W_W,
        DMA_W_B,
        DMA_INV
    } dma_state_t;

    dma_state_t dma_state;

    assign noc_tx_bwd_tieoff.credit = '1;
    assign noc_rx_tieoff            = '0;
    assign device_busy              = gpu_busy || dma_busy;
    assign dma_path_active          = (dma_state != DMA_IDLE);

    gpu_top #(
        .NODE_ID(NODE_ID)
    ) u_gpu (
        .clk(clk),
        .rst_n(rst_n && !gpu_soft_reset_pulse),
        .noc_tx(noc_tx_unused),
        .noc_tx_bwd(noc_tx_bwd_tieoff),
        .noc_rx(noc_rx_tieoff),
        .noc_rx_bwd(noc_rx_bwd_unused),
        .direct_ctrl_en(1'b1),
        .direct_cmd(mmio_cmd),
        .direct_cmd_data(mmio_cmd_data),
        .direct_cmd_valid(mmio_cmd_valid),
        .direct_status_data(raw_status),
        .direct_gpu_busy(gpu_busy),
        .mem_araddr(gpu_mem_araddr),
        .mem_arvalid(gpu_mem_arvalid),
        .mem_arready(gpu_mem_arready),
        .mem_rdata(gpu_mem_rdata),
        .mem_rvalid(gpu_mem_rvalid),
        .mem_rready(gpu_mem_rready),
        .mem_awaddr(gpu_mem_awaddr),
        .mem_awvalid(gpu_mem_awvalid),
        .mem_awready(gpu_mem_awready),
        .mem_wdata(gpu_mem_wdata),
        .mem_wstrb(gpu_mem_wstrb),
        .mem_wvalid(gpu_mem_wvalid),
        .mem_wready(gpu_mem_wready),
        .mem_bvalid(gpu_mem_bvalid),
        .mem_bready(gpu_mem_bready),
        .cache_inv_valid(gpu_cache_inv_valid),
        .cache_inv_addr(gpu_cache_inv_addr),
        .cache_inv_ready(gpu_cache_inv_ready)
    );

    assign ack = req;
    assign mem_arvalid = dma_path_active ? (dma_state == DMA_R_REQ) : gpu_mem_arvalid;
    assign mem_araddr  = dma_path_active ? {32'h0, dma_src_cur[31:4], 4'b0} : gpu_mem_araddr;
    assign mem_rready  = dma_path_active ? (dma_state == DMA_R_WAIT) : gpu_mem_rready;
    assign mem_awvalid = dma_path_active ? (dma_state == DMA_W_AW) : gpu_mem_awvalid;
    assign mem_awaddr  = dma_path_active ? {32'h0, dma_dst_cur[31:4], 4'b0} : gpu_mem_awaddr;
    assign mem_wvalid  = dma_path_active ? (dma_state == DMA_W_W) : gpu_mem_wvalid;
    assign mem_wdata   = dma_path_active ? dma_wdata_line : gpu_mem_wdata;
    assign mem_wstrb   = dma_path_active ? dma_wstrb_line : gpu_mem_wstrb;
    assign mem_bready  = dma_path_active ? (dma_state == DMA_W_B) : gpu_mem_bready;
    assign cache_inv_valid = dma_path_active ? (dma_state == DMA_INV) : gpu_cache_inv_valid;
    assign cache_inv_addr  = dma_path_active ? {32'h0, dma_inv_addr_reg[31:4], 4'b0}
                                             : gpu_cache_inv_addr;
    assign gpu_mem_arready = (!dma_path_active) ? mem_arready : 1'b0;
    assign gpu_mem_rdata   = mem_rdata;
    assign gpu_mem_rvalid  = (!dma_path_active) ? mem_rvalid : 1'b0;
    assign gpu_mem_awready = (!dma_path_active) ? mem_awready : 1'b0;
    assign gpu_mem_wready  = (!dma_path_active) ? mem_wready : 1'b0;
    assign gpu_mem_bvalid  = (!dma_path_active) ? mem_bvalid : 1'b0;
    assign gpu_cache_inv_ready = (!dma_path_active) ? cache_inv_ready : 1'b0;

    always_comb begin
        dma_wdata_line = 128'h0;
        dma_wstrb_line = 16'h0;
        case (dma_dst_cur[3:2])
            2'd0: begin
                dma_wdata_line[31:0]   = dma_word_buf;
                dma_wstrb_line         = 16'h000f;
            end
            2'd1: begin
                dma_wdata_line[63:32]  = dma_word_buf;
                dma_wstrb_line         = 16'h00f0;
            end
            2'd2: begin
                dma_wdata_line[95:64]  = dma_word_buf;
                dma_wstrb_line         = 16'h0f00;
            end
            default: begin
                dma_wdata_line[127:96] = dma_word_buf;
                dma_wstrb_line         = 16'hf000;
            end
        endcase
    end

    always_comb begin
        rdata = 32'h0;
        case (addr[7:0])
            REG_CMD:       rdata = {28'h0, last_cmd};
            REG_DATA:      rdata = data_shadow;
            REG_STATUS:    rdata = {raw_status[15:0], 14'h0, device_busy, !device_busy};
            REG_ID:        rdata = GPU_MMIO_ID;
            REG_LAUNCHES:  rdata = launch_count;
            REG_RAWSTATUS: rdata = raw_status;
            REG_CONTROL:   rdata = {31'h0, gpu_soft_reset_pulse};
            REG_DMA_SRC:   rdata = dma_src_cfg;
            REG_DMA_DST:   rdata = dma_dst_cfg;
            REG_DMA_WORDS: rdata = dma_words_cfg;
            REG_DMA_CTRL:  rdata = 32'h0;
            REG_DMA_STATUS:rdata = {dma_words_left[15:0], 14'h0, dma_busy, !dma_busy};
            default:       rdata = 32'h0;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n || gpu_soft_reset_pulse) begin
            data_shadow   <= 32'h0;
            last_cmd      <= CMD_NOP;
            mmio_cmd      <= CMD_NOP;
            mmio_cmd_data <= 32'h0;
            mmio_cmd_valid <= 1'b0;
            launch_count  <= 32'h0;
            gpu_soft_reset_pulse <= 1'b0;
            dma_src_cfg   <= 32'h0;
            dma_dst_cfg   <= 32'h0;
            dma_words_cfg <= 32'h0;
            dma_src_cur   <= 32'h0;
            dma_dst_cur   <= 32'h0;
            dma_words_left<= 32'h0;
            dma_word_buf  <= 32'h0;
            dma_inv_addr_reg <= 32'h0;
            dma_busy      <= 1'b0;
            dma_state     <= DMA_IDLE;
        end else begin
            mmio_cmd_valid <= 1'b0;
            gpu_soft_reset_pulse <= 1'b0;

            if (req && we) begin
                case (addr[7:0])
                    REG_DATA: begin
                        data_shadow <= wdata;
                    end
                    REG_CMD: begin
                        last_cmd      <= wdata[3:0];
                        mmio_cmd      <= gpu_cmd_e'(wdata[3:0]);
                        mmio_cmd_data <= data_shadow;
                        mmio_cmd_valid <= 1'b1;
                        if (gpu_cmd_e'(wdata[3:0]) == CMD_LAUNCH)
                            launch_count <= launch_count + 32'd1;
                    end
                    REG_CONTROL: begin
                        if ((wdata & CTRL_SOFT_RESET) != 32'h0)
                            gpu_soft_reset_pulse <= 1'b1;
                    end
                    REG_DMA_SRC: begin
                        dma_src_cfg <= wdata;
                    end
                    REG_DMA_DST: begin
                        dma_dst_cfg <= wdata;
                    end
                    REG_DMA_WORDS: begin
                        dma_words_cfg <= wdata;
                    end
                    REG_DMA_CTRL: begin
                        if (((wdata & DMA_CTRL_START_COPY) != 32'h0) &&
                            !dma_busy && (dma_words_cfg != 32'h0)) begin
                            dma_src_cur    <= dma_src_cfg;
                            dma_dst_cur    <= dma_dst_cfg;
                            dma_words_left <= dma_words_cfg;
                            dma_busy       <= 1'b1;
                            dma_state      <= DMA_R_REQ;
                        end
                    end
                    default: begin
                    end
                endcase
            end

            case (dma_state)
                DMA_IDLE: begin
                end

                DMA_R_REQ: begin
                    if (mem_arready)
                        dma_state <= DMA_R_WAIT;
                end

                DMA_R_WAIT: begin
                    if (mem_rvalid) begin
                        case (dma_src_cur[3:2])
                            2'd0: dma_word_buf <= mem_rdata[31:0];
                            2'd1: dma_word_buf <= mem_rdata[63:32];
                            2'd2: dma_word_buf <= mem_rdata[95:64];
                            default: dma_word_buf <= mem_rdata[127:96];
                        endcase
                        dma_state <= DMA_W_AW;
                    end
                end

                DMA_W_AW: begin
                    if (mem_awready)
                        dma_state <= DMA_W_W;
                end

                DMA_W_W: begin
                    if (mem_wready)
                        dma_state <= DMA_W_B;
                end

                DMA_W_B: begin
                    if (mem_bvalid) begin
                        dma_inv_addr_reg <= dma_dst_cur;
                        dma_state <= DMA_INV;
                    end
                end

                DMA_INV: begin
                    if (cache_inv_ready) begin
                        dma_src_cur <= dma_src_cur + 32'd4;
                        dma_dst_cur <= dma_dst_cur + 32'd4;
                        if (dma_words_left <= 32'd1) begin
                            dma_words_left <= 32'h0;
                            dma_busy <= 1'b0;
                            dma_state <= DMA_IDLE;
                        end else begin
                            dma_words_left <= dma_words_left - 32'd1;
                            dma_state <= DMA_R_REQ;
                        end
                    end
                end

                default: begin
                    dma_state <= DMA_IDLE;
                end
            endcase
        end
    end

endmodule
