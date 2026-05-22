// ============================================================================
// NoC System with Security Island Integration Example
// ============================================================================
// Demonstrates how to integrate security island into the NoC mesh.
// Topology:
//   - CPU at node 0 (0,0)
//   - Security Island at node 5 (1,1)
//   - Memory at node 15 (3,3)
// ============================================================================
module noc_system_with_security
    import noc_pkg::*;
(
    input  logic clk,
    input  logic rst_n,

    // CPU AXI interface
    input  logic [31:0] cpu_araddr,
    input  logic        cpu_arvalid,
    output logic        cpu_arready,
    output logic [31:0] cpu_rdata,
    output logic [1:0]  cpu_rresp,
    output logic        cpu_rvalid,
    input  logic        cpu_rready,
    input  logic [31:0] cpu_awaddr,
    input  logic        cpu_awvalid,
    output logic        cpu_awready,
    input  logic [31:0] cpu_wdata,
    input  logic [3:0]  cpu_wstrb,
    input  logic        cpu_wvalid,
    output logic        cpu_wready,
    output logic [1:0]  cpu_bresp,
    output logic        cpu_bvalid,
    input  logic        cpu_bready,

    // Memory AXI interface
    output logic [31:0] mem_araddr,
    output logic        mem_arvalid,
    input  logic        mem_arready,
    input  logic [31:0] mem_rdata,
    input  logic        mem_rvalid,
    output logic        mem_rready,
    output logic [31:0] mem_awaddr,
    output logic        mem_awvalid,
    input  logic        mem_awready,
    output logic [31:0] mem_wdata,
    output logic [3:0]  mem_wstrb,
    output logic        mem_wvalid,
    input  logic        mem_wready,
    input  logic        mem_bvalid,
    output logic        mem_bready
);

    // ========================================================================
    // NoC Mesh Interfaces
    // ========================================================================
    channel_fwd_t [15:0] local_in;
    channel_bwd_t [15:0] local_in_bwd;
    channel_fwd_t [15:0] local_out;
    channel_bwd_t [15:0] local_out_bwd;

    // ========================================================================
    // CPU Node (0,0) - Node 0
    // ========================================================================
    cpu_noc_node #(
        .NODE_ID(8'h00),
        .MEM_NODE_ID(8'h11)  // Points to security island
    ) u_cpu_node (
        .clk(clk),
        .rst_n(rst_n),
        .s_araddr(cpu_araddr),
        .s_arvalid(cpu_arvalid),
        .s_arready(cpu_arready),
        .s_rdata(cpu_rdata),
        .s_rresp(cpu_rresp),
        .s_rvalid(cpu_rvalid),
        .s_rready(cpu_rready),
        .s_awaddr(cpu_awaddr),
        .s_awvalid(cpu_awvalid),
        .s_awready(cpu_awready),
        .s_wdata(cpu_wdata),
        .s_wstrb(cpu_wstrb),
        .s_wvalid(cpu_wvalid),
        .s_wready(cpu_wready),
        .s_bresp(cpu_bresp),
        .s_bvalid(cpu_bvalid),
        .s_bready(cpu_bready),
        .noc_tx(local_in[0]),
        .noc_tx_bwd(local_in_bwd[0]),
        .noc_rx(local_out[0]),
        .noc_rx_bwd(local_out_bwd[0])
    );

    // ========================================================================
    // Security Island (1,1) - Node 5
    // ========================================================================
    security_island #(
        .NODE_ID(8'h11),
        .MEM_NODE_ID(8'hF0)  // Points to memory
    ) u_security_island (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(local_in[5]),
        .noc_tx_bwd(local_in_bwd[5]),
        .noc_rx(local_out[5]),
        .noc_rx_bwd(local_out_bwd[5])
    );

    // ========================================================================
    // Memory Node (3,3) - Node 15
    // ========================================================================
    mem_noc_node #(
        .NODE_ID(8'hF0)
    ) u_mem_node (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(local_in[15]),
        .noc_tx_bwd(local_in_bwd[15]),
        .noc_rx(local_out[15]),
        .noc_rx_bwd(local_out_bwd[15]),
        .m_araddr(mem_araddr),
        .m_arvalid(mem_arvalid),
        .m_arready(mem_arready),
        .m_rdata(mem_rdata),
        .m_rvalid(mem_rvalid),
        .m_rready(mem_rready),
        .m_awaddr(mem_awaddr),
        .m_awvalid(mem_awvalid),
        .m_awready(mem_awready),
        .m_wdata(mem_wdata),
        .m_wstrb(mem_wstrb),
        .m_wvalid(mem_wvalid),
        .m_wready(mem_wready),
        .m_bvalid(mem_bvalid),
        .m_bready(mem_bready)
    );

    // ========================================================================
    // Unused Nodes - Tie off
    // ========================================================================
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : gen_unused
            if (i != 0 && i != 5 && i != 15) begin
                assign local_in[i] = '0;
                assign local_out_bwd[i] = '0;
            end
        end
    endgenerate

    // ========================================================================
    // NoC Mesh
    // ========================================================================
    mesh_noc_top u_mesh (
        .clk(clk),
        .rst_n(rst_n),
        .local_in(local_in),
        .local_in_bwd(local_in_bwd),
        .local_out(local_out),
        .local_out_bwd(local_out_bwd)
    );

endmodule
