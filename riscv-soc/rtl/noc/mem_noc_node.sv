// ============================================================================
// Memory NoC Node Adapter
// ============================================================================
// Receives NoC packets from CPU/GPU nodes, issues AXI4 transactions to the
// shared memory, and returns responses.
//
// Payload layout matches cpu_noc_node:
//   [109]     = we
//   [108:77]  = addr[31:0]
//   [76:45]   = wdata[31:0]
//   [44:41]   = wstrb[3:0]
//   [40:9]    = rdata[31:0] (response)
// ============================================================================
module mem_noc_node
    import noc_pkg::*;
#(
    parameter int NODE_ID = 8'hF0
)(
    input  logic clk,
    input  logic rst_n,

    // ---- NoC interface ----
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd,

    // ---- AXI4 master (to shared memory) ----
    output logic [31:0] m_araddr,
    output logic        m_arvalid,
    input  logic        m_arready,
    input  logic [31:0] m_rdata,
    input  logic        m_rvalid,
    output logic        m_rready,

    output logic [31:0] m_awaddr,
    output logic        m_awvalid,
    input  logic        m_awready,
    output logic [31:0] m_wdata,
    output logic [3:0]  m_wstrb,
    output logic        m_wvalid,
    input  logic        m_wready,
    input  logic        m_bvalid,
    output logic        m_bready
);

    logic [3:0] node_x_id, node_y_id;
    assign node_x_id = NODE_ID[3:0];
    assign node_y_id = NODE_ID[7:4];

    // -----------------------------------------------------------------------
    // RX: latch incoming request
    // -----------------------------------------------------------------------
    logic        req_valid_r;
    logic        req_we_r;
    logic [31:0] req_addr_r;
    logic [31:0] req_wdata_r;
    logic [3:0]  req_wstrb_r;
    logic [7:0]  req_src_r;    // reply-to address

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_valid_r  <= 1'b0;
            req_we_r     <= 1'b0;
            req_addr_r   <= 32'h0;
            req_wdata_r  <= 32'h0;
            req_wstrb_r  <= 4'h0;
            req_src_r    <= 8'h0;
        end else if (noc_rx.valid && !req_valid_r) begin
            req_valid_r  <= 1'b1;
            req_we_r     <= noc_rx.flit.payload[109];
            req_addr_r   <= noc_rx.flit.payload[108:77];
            req_wdata_r  <= noc_rx.flit.payload[76:45];
            req_wstrb_r  <= noc_rx.flit.payload[44:41];
            req_src_r    <= noc_rx.flit.src_addr;
        end else if (axi_done) begin
            req_valid_r  <= 1'b0;
        end
    end

    assign noc_rx_bwd.credit = req_valid_r ? '0 : '1;

    // -----------------------------------------------------------------------
    // AXI FSM
    // -----------------------------------------------------------------------
    typedef enum logic [2:0] {
        AXI_IDLE,
        AXI_RADDR,
        AXI_RDATA,
        AXI_WADDR,
        AXI_WDATA,
        AXI_WRESP
    } axi_state_e;

    axi_state_e axi_curr, axi_next;
    logic [31:0] rdata_r;
    logic        axi_done;

    // Segment 1
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            axi_curr <= AXI_IDLE;
            rdata_r  <= 32'h0;
        end else begin
            axi_curr <= axi_next;
            if (axi_curr == AXI_RDATA && m_rvalid)
                rdata_r <= m_rdata;
        end
    end

    // Segment 2
    always_comb begin
        axi_next = axi_curr;
        case (axi_curr)
            AXI_IDLE: begin
                if (req_valid_r)
                    axi_next = req_we_r ? AXI_WADDR : AXI_RADDR;
            end
            AXI_RADDR: if (m_arready) axi_next = AXI_RDATA;
            AXI_RDATA: if (m_rvalid)  axi_next = AXI_IDLE;
            AXI_WADDR: if (m_awready) axi_next = AXI_WDATA;
            AXI_WDATA: if (m_wready)  axi_next = AXI_WRESP;
            AXI_WRESP: if (m_bvalid)  axi_next = AXI_IDLE;
            default:   axi_next = AXI_IDLE;
        endcase
    end

    assign axi_done = (axi_curr == AXI_RDATA && m_rvalid) ||
                      (axi_curr == AXI_WRESP  && m_bvalid);

    // Segment 3
    assign m_arvalid = (axi_curr == AXI_RADDR);
    assign m_araddr  = req_addr_r;
    assign m_rready  = (axi_curr == AXI_RDATA);

    assign m_awvalid = (axi_curr == AXI_WADDR);
    assign m_awaddr  = req_addr_r;
    assign m_wvalid  = (axi_curr == AXI_WDATA);
    assign m_wdata   = req_wdata_r;
    assign m_wstrb   = req_wstrb_r;
    assign m_bready  = (axi_curr == AXI_WRESP);

    // -----------------------------------------------------------------------
    // TX: send response back to requester
    // -----------------------------------------------------------------------
    logic resp_pending_r;
    logic [31:0] resp_data_r;
    logic [7:0]  resp_dst_r;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            resp_pending_r <= 1'b0;
            resp_data_r    <= 32'h0;
            resp_dst_r     <= 8'h0;
        end else begin
            if (axi_done && !resp_pending_r) begin
                resp_pending_r <= 1'b1;
                resp_data_r    <= rdata_r;
                resp_dst_r     <= req_src_r;
            end else if (resp_pending_r && noc_tx_bwd.credit[0]) begin
                resp_pending_r <= 1'b0;
            end
        end
    end

    always_comb begin
        noc_tx.valid              = 1'b0;
        noc_tx.flit.flit_type     = FLIT_SINGLE;
        noc_tx.flit.src_addr      = {node_y_id, node_x_id};
        noc_tx.flit.dst_addr      = resp_dst_r;
        noc_tx.flit.payload       = '0;
        noc_tx.vc_id              = 2'b00;
        if (resp_pending_r && noc_tx_bwd.credit[0]) begin
            noc_tx.valid                  = 1'b1;
            noc_tx.flit.payload[40:9]     = resp_data_r;
        end
    end

endmodule
