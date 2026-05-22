// CPU to NoC Interface Adapter
module cpu_noc_adapter
    import noc_pkg::*;
#(
    parameter int NODE_ID = 0
)(
    input  logic clk,
    input  logic rst_n,

    // CPU side (simplified AXI-like)
    input  logic        cpu_req_valid,
    output logic        cpu_req_ready,
    input  logic [63:0] cpu_req_addr,
    input  logic [63:0] cpu_req_data,
    input  logic        cpu_req_we,

    output logic        cpu_resp_valid,
    input  logic        cpu_resp_ready,
    output logic [63:0] cpu_resp_data,

    // NoC side
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd
);

    logic [3:0] node_x, node_y;
    assign node_x = NODE_ID[3:0];
    assign node_y = NODE_ID[7:4];

    // TX path
    typedef enum logic [1:0] {
        TX_IDLE,
        TX_SEND,
        TX_WAIT
    } tx_state_t;

    tx_state_t tx_state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state <= TX_IDLE;
            noc_tx.valid <= 1'b0;
            cpu_req_ready <= 1'b0;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    cpu_req_ready <= 1'b1;
                    if (cpu_req_valid && noc_tx_bwd.credit[0]) begin
                        noc_tx.valid <= 1'b1;
                        noc_tx.flit.flit_type <= FLIT_SINGLE;
                        noc_tx.flit.src_addr <= {node_y, node_x};
                        noc_tx.flit.dst_addr <= cpu_req_addr[7:0];
                        noc_tx.flit.payload <= {cpu_req_we, 17'b0, cpu_req_data, cpu_req_addr[31:8]};
                        noc_tx.vc_id <= 2'b01;
                        tx_state <= TX_SEND;
                        cpu_req_ready <= 1'b0;
                    end
                end

                TX_SEND: begin
                    noc_tx.valid <= 1'b0;
                    tx_state <= TX_WAIT;
                end

                TX_WAIT: begin
                    if (cpu_resp_valid && cpu_resp_ready) begin
                        tx_state <= TX_IDLE;
                    end
                end
            endcase
        end
    end

    // RX path
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cpu_resp_valid <= 1'b0;
            noc_rx_bwd.credit <= '1;
        end else begin
            if (noc_rx.valid) begin
                cpu_resp_valid <= 1'b1;
                cpu_resp_data <= noc_rx.flit.payload[63:0];
            end else if (cpu_resp_ready) begin
                cpu_resp_valid <= 1'b0;
            end
            noc_rx_bwd.credit <= '1;
        end
    end

endmodule
