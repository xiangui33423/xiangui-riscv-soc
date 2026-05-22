// ============================================================================
// CPU NoC Node Adapter
// ============================================================================
// Bridges a RISC-V CPU's AXI4-Lite data port to a NoC flit interface.
// - Serialises read/write requests into FLIT_SINGLE packets
// - Payload layout [109:0]:
//     [109]    = we
//     [108:77] = addr[31:0]
//     [76:45]  = wdata[31:0]
//     [44:41]  = wstrb[3:0]
//     [40:9]   = rdata[31:0]  (response only)
//     [8:0]    = reserved
// ============================================================================
module cpu_noc_node
    import noc_pkg::*;
#(
    parameter int NODE_ID     = 0,   // [7:4]=Y [3:0]=X
    parameter int MEM_NODE_ID = 8'h11 // default to security island
)(
    input  logic clk,
    input  logic rst_n,

    // ---- AXI4-Lite slave (from CPU data port) ----
    // Read address
    input  logic [31:0] s_araddr,
    input  logic        s_arvalid,
    output logic        s_arready,
    // Read data
    output logic [31:0] s_rdata,
    output logic [1:0]  s_rresp,
    output logic        s_rvalid,
    input  logic        s_rready,
    // Write address
    input  logic [31:0] s_awaddr,
    input  logic        s_awvalid,
    output logic        s_awready,
    // Write data
    input  logic [31:0] s_wdata,
    input  logic [3:0]  s_wstrb,
    input  logic        s_wvalid,
    output logic        s_wready,
    // Write response
    output logic [1:0]  s_bresp,
    output logic        s_bvalid,
    input  logic        s_bready,

    // ---- NoC interface ----
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd
);

    // -----------------------------------------------------------------------
    // Internal signals
    // -----------------------------------------------------------------------
    logic [3:0] node_x_id, node_y_id;
    assign node_x_id = NODE_ID[3:0];
    assign node_y_id = NODE_ID[7:4];

    // Pending transaction type
    typedef enum logic [1:0] {
        PEND_NONE  = 2'b00,
        PEND_READ  = 2'b01,
        PEND_WRITE = 2'b10
    } pend_e;

    // TX FSM
    typedef enum logic [1:0] {
        TX_IDLE,
        TX_SEND,
        TX_WAIT_RESP
    } tx_state_e;

    tx_state_e tx_state_curr, tx_state_next;
    pend_e     pending_type;

    logic [31:0] req_addr_r;
    logic [31:0] req_wdata_r;
    logic [3:0]  req_wstrb_r;
    logic        req_we_r;

    // -----------------------------------------------------------------------
    // Segment 1: TX state register
    // -----------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state_curr <= TX_IDLE;
            pending_type  <= PEND_NONE;
            req_addr_r    <= 32'h0;
            req_wdata_r   <= 32'h0;
            req_wstrb_r   <= 4'h0;
            req_we_r      <= 1'b0;
        end else begin
            tx_state_curr <= tx_state_next;
            if (tx_state_curr == TX_IDLE) begin
                // Latch write request (priority over read)
                if (s_awvalid && s_wvalid) begin
                    req_addr_r  <= s_awaddr;
                    req_wdata_r <= s_wdata;
                    req_wstrb_r <= s_wstrb;
                    req_we_r    <= 1'b1;
                    pending_type <= PEND_WRITE;
                end else if (s_arvalid) begin
                    req_addr_r  <= s_araddr;
                    req_wdata_r <= 32'h0;
                    req_wstrb_r <= 4'h0;
                    req_we_r    <= 1'b0;
                    pending_type <= PEND_READ;
                end
            end
        end
    end

    // -----------------------------------------------------------------------
    // Segment 2: TX next-state logic
    // -----------------------------------------------------------------------
    always_comb begin
        tx_state_next = tx_state_curr;
        case (tx_state_curr)
            TX_IDLE: begin
                if ((s_awvalid && s_wvalid) || s_arvalid)
                    tx_state_next = TX_SEND;
            end
            TX_SEND: begin
                if (noc_tx_bwd.credit[0])
                    tx_state_next = TX_WAIT_RESP;
            end
            TX_WAIT_RESP: begin
                if (noc_rx.valid)
                    tx_state_next = TX_IDLE;
            end
            default: tx_state_next = TX_IDLE;
        endcase
    end

    // -----------------------------------------------------------------------
    // Segment 3: TX output logic
    // -----------------------------------------------------------------------
    always_comb begin
        noc_tx.valid           = 1'b0;
        noc_tx.flit.flit_type  = FLIT_SINGLE;
        noc_tx.flit.src_addr   = {node_y_id, node_x_id};
        noc_tx.flit.dst_addr   = MEM_NODE_ID[7:0];
        noc_tx.flit.payload    = '0;
        noc_tx.vc_id           = 2'b01;

        if (tx_state_curr == TX_SEND && noc_tx_bwd.credit[0]) begin
            noc_tx.valid                   = 1'b1;
            noc_tx.flit.payload[109]       = req_we_r;
            noc_tx.flit.payload[108:77]    = req_addr_r;
            noc_tx.flit.payload[76:45]     = req_wdata_r;
            noc_tx.flit.payload[44:41]     = req_wstrb_r;
        end
    end

    // AXI handshake outputs
    assign s_arready = (tx_state_curr == TX_IDLE) && !s_awvalid && s_arvalid;
    assign s_awready = (tx_state_curr == TX_IDLE) && s_awvalid && s_wvalid;
    assign s_wready  = (tx_state_curr == TX_IDLE) && s_awvalid && s_wvalid;

    // -----------------------------------------------------------------------
    // RX: receive response from memory node
    // -----------------------------------------------------------------------
    logic resp_valid_r;
    logic [31:0] resp_rdata_r;
    logic        resp_we_r;   // track what we were waiting for

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            resp_valid_r  <= 1'b0;
            resp_rdata_r  <= 32'h0;
            resp_we_r     <= 1'b0;
        end else begin
            if (noc_rx.valid && tx_state_curr == TX_WAIT_RESP) begin
                resp_valid_r <= 1'b1;
                resp_rdata_r <= noc_rx.flit.payload[40:9];
                resp_we_r    <= req_we_r;
            end else if ((s_rready && s_rvalid) || (s_bready && s_bvalid)) begin
                resp_valid_r <= 1'b0;
            end
        end
    end

    assign noc_rx_bwd.credit = '1;

    // AXI response outputs
    assign s_rvalid = resp_valid_r && !resp_we_r;
    assign s_rdata  = resp_rdata_r;
    assign s_rresp  = 2'b00;

    assign s_bvalid = resp_valid_r && resp_we_r;
    assign s_bresp  = 2'b00;

endmodule
