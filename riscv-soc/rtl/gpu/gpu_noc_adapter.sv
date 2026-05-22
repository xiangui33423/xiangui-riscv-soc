// GPU NoC Adapter - Connects GPU to NoC
module gpu_noc_adapter
    import noc_pkg::*;
    import gpu_pkg::*;
#(
    parameter logic [7:0] NODE_ID = 8'h22  // GPU node address
)(
    input  logic clk,
    input  logic rst_n,

    // NoC interface
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd,

    // GPU control interface
    output logic [3:0]  cmd,
    output logic [31:0] cmd_data,
    output logic        cmd_valid,
    input  logic [31:0] status_data,
    input  logic        gpu_busy
);

    logic [3:0] node_x, node_y;
    assign node_x = NODE_ID[3:0];
    assign node_y = NODE_ID[7:4];

    // RX: Receive commands from NoC
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cmd_valid <= 1'b0;
            noc_rx_bwd.credit <= '1;
        end else begin
            if (noc_rx.valid) begin
                cmd <= noc_rx.flit.payload[67:64];
                cmd_data <= noc_rx.flit.payload[31:0];
                cmd_valid <= 1'b1;
            end else begin
                cmd_valid <= 1'b0;
            end
            noc_rx_bwd.credit <= '1;
        end
    end

    // TX: Send responses to NoC
    typedef enum logic [1:0] {
        TX_IDLE,
        TX_SEND
    } tx_state_t;

    tx_state_t tx_state;
    logic [7:0] resp_dst;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state <= TX_IDLE;
            noc_tx.valid <= 1'b0;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    if (noc_rx.valid && noc_tx_bwd.credit[0]) begin
                        resp_dst <= noc_rx.flit.src_addr;
                        tx_state <= TX_SEND;
                    end
                end
                TX_SEND: begin
                    noc_tx.valid <= 1'b1;
                    noc_tx.flit.flit_type <= FLIT_SINGLE;
                    noc_tx.flit.src_addr <= {node_y, node_x};
                    noc_tx.flit.dst_addr <= resp_dst;
                    noc_tx.flit.payload <= {79'h0, status_data};
                    noc_tx.vc_id <= 2'b01;
                    tx_state <= TX_IDLE;
                end
            endcase
        end
    end

endmodule
