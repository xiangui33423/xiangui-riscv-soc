// ============================================================================
// mem_ctrl_top.sv
// ============================================================================
// Description: 顶层封装，实例化 axi_arbiter + dram_ctrl
//              N_MASTERS=1 时可直连 L3 cache mem_* 端口
// ============================================================================

module mem_ctrl_top #(
    parameter int N_MASTERS      = 4,
    parameter int ADDR_WIDTH     = 64,
    parameter int DATA_WIDTH     = 128,
    parameter int STRB_WIDTH     = 16,
    parameter int NUM_BANKS      = 4,
    parameter int ROWS_PER_BANK  = 32,
    parameter int COLS_PER_ROW   = 4,
    parameter int CLK_PERIOD_NS  = 1,
    parameter int T_CL_NS        = 14,
    parameter int T_RCD_NS       = 14,
    parameter int T_RP_NS        = 14,
    parameter int T_RAS_NS       = 32,
    parameter int T_WR_NS        = 15,
    parameter int T_CTRL_NS      = 5,
    parameter int RD_QUEUE_DEPTH = 32,
    parameter int WR_QUEUE_DEPTH = 32
) (
    input  logic clk,
    input  logic rst_n,

    // N_MASTERS 个 AXI slave 端口
    input  logic [ADDR_WIDTH-1:0] s_araddr  [N_MASTERS],
    input  logic [N_MASTERS-1:0]  s_arvalid,
    output logic [N_MASTERS-1:0]  s_arready,

    output logic [DATA_WIDTH-1:0] s_rdata   [N_MASTERS],
    output logic [N_MASTERS-1:0]  s_rvalid,
    input  logic [N_MASTERS-1:0]  s_rready,

    input  logic [ADDR_WIDTH-1:0] s_awaddr  [N_MASTERS],
    input  logic [N_MASTERS-1:0]  s_awvalid,
    output logic [N_MASTERS-1:0]  s_awready,

    input  logic [DATA_WIDTH-1:0] s_wdata   [N_MASTERS],
    input  logic [STRB_WIDTH-1:0] s_wstrb   [N_MASTERS],
    input  logic [N_MASTERS-1:0]  s_wvalid,
    output logic [N_MASTERS-1:0]  s_wready,

    output logic [N_MASTERS-1:0]  s_bvalid,
    input  logic [N_MASTERS-1:0]  s_bready
);

    // 仲裁器 → DRAM 控制器内部总线
    logic [ADDR_WIDTH-1:0]  arb_araddr;
    logic                   arb_arvalid, arb_arready;
    logic [DATA_WIDTH-1:0]  arb_rdata;
    logic                   arb_rvalid,  arb_rready;
    logic [ADDR_WIDTH-1:0]  arb_awaddr;
    logic                   arb_awvalid, arb_awready;
    logic [DATA_WIDTH-1:0]  arb_wdata;
    logic [STRB_WIDTH-1:0]  arb_wstrb;
    logic                   arb_wvalid,  arb_wready;
    logic                   arb_bvalid,  arb_bready;

    axi_arbiter #(
        .N_MASTERS      (N_MASTERS),
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .STRB_WIDTH     (STRB_WIDTH),
        .NUM_BANKS      (NUM_BANKS),
        .ROWS_PER_BANK  (ROWS_PER_BANK),
        .CLK_PERIOD_NS  (CLK_PERIOD_NS),
        .T_CL_NS        (T_CL_NS),
        .T_RCD_NS       (T_RCD_NS),
        .T_RP_NS        (T_RP_NS),
        .T_RAS_NS       (T_RAS_NS),
        .T_WR_NS        (T_WR_NS),
        .T_CTRL_NS      (T_CTRL_NS),
        .RD_QUEUE_DEPTH (RD_QUEUE_DEPTH),
        .WR_QUEUE_DEPTH (WR_QUEUE_DEPTH)
    ) u_arbiter (
        .clk        (clk),
        .rst_n      (rst_n),
        .s_araddr   (s_araddr),
        .s_arvalid  (s_arvalid),
        .s_arready  (s_arready),
        .s_rdata    (s_rdata),
        .s_rvalid   (s_rvalid),
        .s_rready   (s_rready),
        .s_awaddr   (s_awaddr),
        .s_awvalid  (s_awvalid),
        .s_awready  (s_awready),
        .s_wdata    (s_wdata),
        .s_wstrb    (s_wstrb),
        .s_wvalid   (s_wvalid),
        .s_wready   (s_wready),
        .s_bvalid   (s_bvalid),
        .s_bready   (s_bready),
        .m_araddr   (arb_araddr),
        .m_arvalid  (arb_arvalid),
        .m_arready  (arb_arready),
        .m_rdata    (arb_rdata),
        .m_rvalid   (arb_rvalid),
        .m_rready   (arb_rready),
        .m_awaddr   (arb_awaddr),
        .m_awvalid  (arb_awvalid),
        .m_awready  (arb_awready),
        .m_wdata    (arb_wdata),
        .m_wstrb    (arb_wstrb),
        .m_wvalid   (arb_wvalid),
        .m_wready   (arb_wready),
        .m_bvalid   (arb_bvalid),
        .m_bready   (arb_bready)
    );

    dram_ctrl #(
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .STRB_WIDTH     (STRB_WIDTH),
        .NUM_BANKS      (NUM_BANKS),
        .ROWS_PER_BANK  (ROWS_PER_BANK),
        .COLS_PER_ROW   (COLS_PER_ROW),
        .CLK_PERIOD_NS  (CLK_PERIOD_NS),
        .T_CL_NS        (T_CL_NS),
        .T_RCD_NS       (T_RCD_NS),
        .T_RP_NS        (T_RP_NS),
        .T_RAS_NS       (T_RAS_NS),
        .T_WR_NS        (T_WR_NS),
        .T_CTRL_NS      (T_CTRL_NS),
        .WR_QUEUE_DEPTH (WR_QUEUE_DEPTH)
    ) u_dram_ctrl (
        .clk        (clk),
        .rst_n      (rst_n),
        .s_araddr   (arb_araddr),
        .s_arvalid  (arb_arvalid),
        .s_arready  (arb_arready),
        .s_rdata    (arb_rdata),
        .s_rvalid   (arb_rvalid),
        .s_rready   (arb_rready),
        .s_awaddr   (arb_awaddr),
        .s_awvalid  (arb_awvalid),
        .s_awready  (arb_awready),
        .s_wdata    (arb_wdata),
        .s_wstrb    (arb_wstrb),
        .s_wvalid   (arb_wvalid),
        .s_wready   (arb_wready),
        .s_bvalid   (arb_bvalid),
        .s_bready   (arb_bready)
    );

endmodule
