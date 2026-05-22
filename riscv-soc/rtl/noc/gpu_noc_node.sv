// ============================================================================
// GPU NoC Node Adapter (normalised)
// ============================================================================
// Sits between the NoC fabric and gpu_top.
// - Receives GPU commands from CPU nodes via NoC
// - Returns GPU status/results via NoC
//
// Command payload layout:
//   [111:108] = cmd[3:0]   (gpu_pkg::gpu_cmd_e)
//   [107:76]  = cmd_data[31:0]
//   [75:0]    = reserved
//
// Response payload layout:
//   [31:0]    = status_data[31:0]
// ============================================================================
module gpu_noc_node
    import noc_pkg::*;
    import gpu_pkg::*;
#(
    parameter int NODE_ID = 8'h22
)(
    input  logic clk,
    input  logic rst_n,

    // ---- NoC interface ----
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd,

    // ---- GPU control interface ----
    output gpu_cmd_e    gpu_cmd,
    output logic [31:0] gpu_cmd_data,
    output logic        gpu_cmd_valid,

    input  logic [31:0] gpu_status,
    input  logic        gpu_busy
);

    logic [3:0] node_x_id, node_y_id;
    assign node_x_id = NODE_ID[3:0];
    assign node_y_id = NODE_ID[7:4];

    // -----------------------------------------------------------------------
    // RX: decode incoming command
    // -----------------------------------------------------------------------
    logic [7:0] cmd_src_r;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpu_cmd_valid <= 1'b0;
            gpu_cmd       <= CMD_NOP;
            gpu_cmd_data  <= 32'h0;
            cmd_src_r     <= 8'h0;
        end else begin
            if (noc_rx.valid) begin
                gpu_cmd_valid <= 1'b1;
                gpu_cmd       <= gpu_cmd_e'(noc_rx.flit.payload[111:108]);
                gpu_cmd_data  <= noc_rx.flit.payload[107:76];
                cmd_src_r     <= noc_rx.flit.src_addr;
            end else begin
                gpu_cmd_valid <= 1'b0;
            end
        end
    end

    assign noc_rx_bwd.credit = '1;

    // -----------------------------------------------------------------------
    // TX: send status response one cycle after command received
    // -----------------------------------------------------------------------
    logic resp_pending_r;
    logic [7:0] resp_dst_r;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            resp_pending_r <= 1'b0;
            resp_dst_r     <= 8'h0;
        end else begin
            if (gpu_cmd_valid && !resp_pending_r) begin
                resp_pending_r <= 1'b1;
                resp_dst_r     <= cmd_src_r;
            end else if (resp_pending_r && noc_tx_bwd.credit[0]) begin
                resp_pending_r <= 1'b0;
            end
        end
    end

    always_comb begin
        noc_tx.valid             = 1'b0;
        noc_tx.flit.flit_type    = FLIT_SINGLE;
        noc_tx.flit.src_addr     = {node_y_id, node_x_id};
        noc_tx.flit.dst_addr     = resp_dst_r;
        noc_tx.flit.payload      = '0;
        noc_tx.vc_id             = 2'b00;
        if (resp_pending_r && noc_tx_bwd.credit[0]) begin
            noc_tx.valid                  = 1'b1;
            noc_tx.flit.payload[31:0]     = gpu_status;
        end
    end

endmodule
