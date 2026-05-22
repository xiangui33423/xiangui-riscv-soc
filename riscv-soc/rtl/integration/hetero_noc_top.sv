// ============================================================================
// Heterogeneous CPU-GPU NoC Top
// ============================================================================
// 4x4 mesh.  Node layout:
//
//   Y\X   0        1        2        3
//    0   CPU-0    CPU-1    CPU-2    CPU-3
//    1   GPU-0    GPU-1    ---      ---
//    2   MEM-0    ---      ---      ---
//    3   ---      ---      ---      ---
//
//  NODE_ID = {Y[3:0], X[3:0]}
//   CPU-0 = 8'h00  CPU-1 = 8'h01  CPU-2 = 8'h02  CPU-3 = 8'h03
//   GPU-0 = 8'h10  GPU-1 = 8'h11
//   MEM-0 = 8'h20
// ============================================================================
module hetero_noc_top
    import noc_pkg::*;
    import gpu_pkg::*;
#(
    parameter int NUM_CPUS = 4,
    parameter int NUM_GPUS = 2,
    parameter logic [7:0] MEM_NODE = 8'h20
)(
    input  logic clk,
    input  logic rst_n,

    // ---- CPU AXI ports (data only; instruction ports connect to local imem) ----
    // CPU 0
    input  logic [31:0] cpu0_araddr,   input  logic cpu0_arvalid, output logic cpu0_arready,
    output logic [31:0] cpu0_rdata,    output logic cpu0_rvalid,  input  logic cpu0_rready,
    output logic [1:0]  cpu0_rresp,
    input  logic [31:0] cpu0_awaddr,   input  logic cpu0_awvalid, output logic cpu0_awready,
    input  logic [31:0] cpu0_wdata,    input  logic [3:0] cpu0_wstrb,
    input  logic        cpu0_wvalid,   output logic cpu0_wready,
    output logic [1:0]  cpu0_bresp,    output logic cpu0_bvalid,  input  logic cpu0_bready,

    // CPU 1
    input  logic [31:0] cpu1_araddr,   input  logic cpu1_arvalid, output logic cpu1_arready,
    output logic [31:0] cpu1_rdata,    output logic cpu1_rvalid,  input  logic cpu1_rready,
    output logic [1:0]  cpu1_rresp,
    input  logic [31:0] cpu1_awaddr,   input  logic cpu1_awvalid, output logic cpu1_awready,
    input  logic [31:0] cpu1_wdata,    input  logic [3:0] cpu1_wstrb,
    input  logic        cpu1_wvalid,   output logic cpu1_wready,
    output logic [1:0]  cpu1_bresp,    output logic cpu1_bvalid,  input  logic cpu1_bready,

    // CPU 2
    input  logic [31:0] cpu2_araddr,   input  logic cpu2_arvalid, output logic cpu2_arready,
    output logic [31:0] cpu2_rdata,    output logic cpu2_rvalid,  input  logic cpu2_rready,
    output logic [1:0]  cpu2_rresp,
    input  logic [31:0] cpu2_awaddr,   input  logic cpu2_awvalid, output logic cpu2_awready,
    input  logic [31:0] cpu2_wdata,    input  logic [3:0] cpu2_wstrb,
    input  logic        cpu2_wvalid,   output logic cpu2_wready,
    output logic [1:0]  cpu2_bresp,    output logic cpu2_bvalid,  input  logic cpu2_bready,

    // CPU 3
    input  logic [31:0] cpu3_araddr,   input  logic cpu3_arvalid, output logic cpu3_arready,
    output logic [31:0] cpu3_rdata,    output logic cpu3_rvalid,  input  logic cpu3_rready,
    output logic [1:0]  cpu3_rresp,
    input  logic [31:0] cpu3_awaddr,   input  logic cpu3_awvalid, output logic cpu3_awready,
    input  logic [31:0] cpu3_wdata,    input  logic [3:0] cpu3_wstrb,
    input  logic        cpu3_wvalid,   output logic cpu3_wready,
    output logic [1:0]  cpu3_bresp,    output logic cpu3_bvalid,  input  logic cpu3_bready,

    // ---- Shared memory AXI master port (off-chip / SRAM controller) ----
    output logic [31:0] mem_araddr,  output logic mem_arvalid,  input  logic mem_arready,
    input  logic [31:0] mem_rdata,   input  logic mem_rvalid,   output logic mem_rready,
    output logic [31:0] mem_awaddr,  output logic mem_awvalid,  input  logic mem_awready,
    output logic [31:0] mem_wdata,   output logic [3:0] mem_wstrb,
    output logic        mem_wvalid,  input  logic mem_wready,
    input  logic        mem_bvalid,  output logic mem_bready
);

    // -----------------------------------------------------------------------
    // NoC fabric wires (16 nodes)
    // -----------------------------------------------------------------------
    channel_fwd_t local_in     [16];
    channel_bwd_t local_in_bwd [16];
    channel_fwd_t local_out    [16];
    channel_bwd_t local_out_bwd[16];

    // -----------------------------------------------------------------------
    // Idle-node tie-off: unused nodes sink credits and emit nothing
    // -----------------------------------------------------------------------
    genvar ni;
    generate
        for (ni = 0; ni < 16; ni++) begin : gen_idle_default
            // Defaults – overridden by actual nodes below
            assign local_in[ni]       = '0;
            assign local_out_bwd[ni].credit = '1;
        end
    endgenerate

    // -----------------------------------------------------------------------
    // CPU nodes  (row Y=0, X=0..3  → node IDs 0x00..0x03)
    // -----------------------------------------------------------------------
    // Helper macro-like localparams for node index
    localparam int CPU0_IDX = 0;   // {Y=0,X=0}
    localparam int CPU1_IDX = 1;
    localparam int CPU2_IDX = 2;
    localparam int CPU3_IDX = 3;
    localparam int GPU0_IDX = 4;   // {Y=1,X=0}
    localparam int GPU1_IDX = 5;   // {Y=1,X=1}
    localparam int MEM0_IDX = 8;   // {Y=2,X=0}

    // ---- CPU-0 ----
    cpu_noc_node #(.NODE_ID(8'h00), .MEM_NODE_ID(MEM_NODE)) u_cpu0 (
        .clk(clk), .rst_n(rst_n),
        .s_araddr(cpu0_araddr), .s_arvalid(cpu0_arvalid), .s_arready(cpu0_arready),
        .s_rdata(cpu0_rdata),   .s_rresp(cpu0_rresp),
        .s_rvalid(cpu0_rvalid), .s_rready(cpu0_rready),
        .s_awaddr(cpu0_awaddr), .s_awvalid(cpu0_awvalid), .s_awready(cpu0_awready),
        .s_wdata(cpu0_wdata),   .s_wstrb(cpu0_wstrb),
        .s_wvalid(cpu0_wvalid), .s_wready(cpu0_wready),
        .s_bresp(cpu0_bresp),   .s_bvalid(cpu0_bvalid), .s_bready(cpu0_bready),
        .noc_tx(local_in[CPU0_IDX]),       .noc_tx_bwd(local_in_bwd[CPU0_IDX]),
        .noc_rx(local_out[CPU0_IDX]),      .noc_rx_bwd(local_out_bwd[CPU0_IDX])
    );

    // ---- CPU-1 ----
    cpu_noc_node #(.NODE_ID(8'h01), .MEM_NODE_ID(MEM_NODE)) u_cpu1 (
        .clk(clk), .rst_n(rst_n),
        .s_araddr(cpu1_araddr), .s_arvalid(cpu1_arvalid), .s_arready(cpu1_arready),
        .s_rdata(cpu1_rdata),   .s_rresp(cpu1_rresp),
        .s_rvalid(cpu1_rvalid), .s_rready(cpu1_rready),
        .s_awaddr(cpu1_awaddr), .s_awvalid(cpu1_awvalid), .s_awready(cpu1_awready),
        .s_wdata(cpu1_wdata),   .s_wstrb(cpu1_wstrb),
        .s_wvalid(cpu1_wvalid), .s_wready(cpu1_wready),
        .s_bresp(cpu1_bresp),   .s_bvalid(cpu1_bvalid), .s_bready(cpu1_bready),
        .noc_tx(local_in[CPU1_IDX]),       .noc_tx_bwd(local_in_bwd[CPU1_IDX]),
        .noc_rx(local_out[CPU1_IDX]),      .noc_rx_bwd(local_out_bwd[CPU1_IDX])
    );

    // ---- CPU-2 ----
    cpu_noc_node #(.NODE_ID(8'h02), .MEM_NODE_ID(MEM_NODE)) u_cpu2 (
        .clk(clk), .rst_n(rst_n),
        .s_araddr(cpu2_araddr), .s_arvalid(cpu2_arvalid), .s_arready(cpu2_arready),
        .s_rdata(cpu2_rdata),   .s_rresp(cpu2_rresp),
        .s_rvalid(cpu2_rvalid), .s_rready(cpu2_rready),
        .s_awaddr(cpu2_awaddr), .s_awvalid(cpu2_awvalid), .s_awready(cpu2_awready),
        .s_wdata(cpu2_wdata),   .s_wstrb(cpu2_wstrb),
        .s_wvalid(cpu2_wvalid), .s_wready(cpu2_wready),
        .s_bresp(cpu2_bresp),   .s_bvalid(cpu2_bvalid), .s_bready(cpu2_bready),
        .noc_tx(local_in[CPU2_IDX]),       .noc_tx_bwd(local_in_bwd[CPU2_IDX]),
        .noc_rx(local_out[CPU2_IDX]),      .noc_rx_bwd(local_out_bwd[CPU2_IDX])
    );

    // ---- CPU-3 ----
    cpu_noc_node #(.NODE_ID(8'h03), .MEM_NODE_ID(MEM_NODE)) u_cpu3 (
        .clk(clk), .rst_n(rst_n),
        .s_araddr(cpu3_araddr), .s_arvalid(cpu3_arvalid), .s_arready(cpu3_arready),
        .s_rdata(cpu3_rdata),   .s_rresp(cpu3_rresp),
        .s_rvalid(cpu3_rvalid), .s_rready(cpu3_rready),
        .s_awaddr(cpu3_awaddr), .s_awvalid(cpu3_awvalid), .s_awready(cpu3_awready),
        .s_wdata(cpu3_wdata),   .s_wstrb(cpu3_wstrb),
        .s_wvalid(cpu3_wvalid), .s_wready(cpu3_wready),
        .s_bresp(cpu3_bresp),   .s_bvalid(cpu3_bvalid), .s_bready(cpu3_bready),
        .noc_tx(local_in[CPU3_IDX]),       .noc_tx_bwd(local_in_bwd[CPU3_IDX]),
        .noc_rx(local_out[CPU3_IDX]),      .noc_rx_bwd(local_out_bwd[CPU3_IDX])
    );

    // -----------------------------------------------------------------------
    // GPU nodes  (row Y=1)
    // -----------------------------------------------------------------------
    gpu_cmd_e    gpu0_cmd,  gpu1_cmd;
    logic [31:0] gpu0_cmd_data, gpu1_cmd_data;
    logic        gpu0_cmd_valid, gpu1_cmd_valid;
    logic [31:0] gpu0_status,   gpu1_status;
    logic        gpu0_busy,     gpu1_busy;

    // ---- GPU-0 NoC node ----
    gpu_noc_node #(.NODE_ID(8'h10)) u_gpu0_noc (
        .clk(clk), .rst_n(rst_n),
        .noc_tx(local_in[GPU0_IDX]),      .noc_tx_bwd(local_in_bwd[GPU0_IDX]),
        .noc_rx(local_out[GPU0_IDX]),     .noc_rx_bwd(local_out_bwd[GPU0_IDX]),
        .gpu_cmd(gpu0_cmd),       .gpu_cmd_data(gpu0_cmd_data),
        .gpu_cmd_valid(gpu0_cmd_valid),
        .gpu_status(gpu0_status), .gpu_busy(gpu0_busy)
    );

    // ---- GPU-0 core ----
    gpu_top #(.NODE_ID(8'h10)) u_gpu0 (
        .clk(clk), .rst_n(rst_n),
        // GPU top still uses its internal NoC adapter for legacy compat;
        // here we drive the direct control interface via gpu_noc_node
        .noc_tx(/* unconnected – driven by gpu_noc_node above */),
        .noc_tx_bwd('1),
        .noc_rx('0),
        .noc_rx_bwd(/* unused */),
        .direct_ctrl_en(1'b1),
        .direct_cmd(gpu0_cmd),
        .direct_cmd_data(gpu0_cmd_data),
        .direct_cmd_valid(gpu0_cmd_valid),
        .direct_status_data(gpu0_status),
        .direct_gpu_busy(gpu0_busy),
        .mem_araddr(), .mem_arvalid(), .mem_arready(1'b0),
        .mem_rdata(128'h0), .mem_rvalid(1'b0), .mem_rready(),
        .mem_awaddr(), .mem_awvalid(), .mem_awready(1'b0),
        .mem_wdata(), .mem_wstrb(), .mem_wvalid(), .mem_wready(1'b0),
        .mem_bvalid(1'b0), .mem_bready(),
        .cache_inv_valid(), .cache_inv_addr(), .cache_inv_ready(1'b1)
    );

    // ---- GPU-1 NoC node ----
    gpu_noc_node #(.NODE_ID(8'h11)) u_gpu1_noc (
        .clk(clk), .rst_n(rst_n),
        .noc_tx(local_in[GPU1_IDX]),      .noc_tx_bwd(local_in_bwd[GPU1_IDX]),
        .noc_rx(local_out[GPU1_IDX]),     .noc_rx_bwd(local_out_bwd[GPU1_IDX]),
        .gpu_cmd(gpu1_cmd),       .gpu_cmd_data(gpu1_cmd_data),
        .gpu_cmd_valid(gpu1_cmd_valid),
        .gpu_status(gpu1_status), .gpu_busy(gpu1_busy)
    );

    gpu_top #(.NODE_ID(8'h11)) u_gpu1 (
        .clk(clk), .rst_n(rst_n),
        .noc_tx(), .noc_tx_bwd('1),
        .noc_rx('0), .noc_rx_bwd(),
        .direct_ctrl_en(1'b1),
        .direct_cmd(gpu1_cmd),
        .direct_cmd_data(gpu1_cmd_data),
        .direct_cmd_valid(gpu1_cmd_valid),
        .direct_status_data(gpu1_status),
        .direct_gpu_busy(gpu1_busy),
        .mem_araddr(), .mem_arvalid(), .mem_arready(1'b0),
        .mem_rdata(128'h0), .mem_rvalid(1'b0), .mem_rready(),
        .mem_awaddr(), .mem_awvalid(), .mem_awready(1'b0),
        .mem_wdata(), .mem_wstrb(), .mem_wvalid(), .mem_wready(1'b0),
        .mem_bvalid(1'b0), .mem_bready(),
        .cache_inv_valid(), .cache_inv_addr(), .cache_inv_ready(1'b1)
    );

    // -----------------------------------------------------------------------
    // Memory node  (row Y=2, X=0  → index 8)
    // -----------------------------------------------------------------------
    mem_noc_node #(.NODE_ID(MEM_NODE)) u_mem0 (
        .clk(clk), .rst_n(rst_n),
        .noc_tx(local_in[MEM0_IDX]),      .noc_tx_bwd(local_in_bwd[MEM0_IDX]),
        .noc_rx(local_out[MEM0_IDX]),     .noc_rx_bwd(local_out_bwd[MEM0_IDX]),
        .m_araddr(mem_araddr), .m_arvalid(mem_arvalid), .m_arready(mem_arready),
        .m_rdata(mem_rdata),   .m_rvalid(mem_rvalid),   .m_rready(mem_rready),
        .m_awaddr(mem_awaddr), .m_awvalid(mem_awvalid), .m_awready(mem_awready),
        .m_wdata(mem_wdata),   .m_wstrb(mem_wstrb),
        .m_wvalid(mem_wvalid), .m_wready(mem_wready),
        .m_bvalid(mem_bvalid), .m_bready(mem_bready)
    );

    // -----------------------------------------------------------------------
    // NoC mesh fabric
    // -----------------------------------------------------------------------
    mesh_noc_top u_mesh (
        .clk(clk),
        .rst_n(rst_n),
        .local_in(local_in),
        .local_in_bwd(local_in_bwd),
        .local_out(local_out),
        .local_out_bwd(local_out_bwd)
    );

endmodule
