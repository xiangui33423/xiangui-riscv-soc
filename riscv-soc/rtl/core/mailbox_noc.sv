// ============================================================================
// NoC Mailbox Peripheral
// ----------------------------------------------------------------------------
// Register map (word offsets from BASE)
//   0x00 TXDATA   [WO] write lower 32-bit payload to send one single-flit packet
//   0x04 TXDEST   [RW] destination node address, format {Y[3:0], X[3:0]}
//   0x08 STATUS   [RO] bit0=rx_valid, bit1=tx_ready, bit2=rx_overflow, bit3=irq
//   0x0C RXDATA   [RO] received payload, read pops one entry
//   0x10 RXSRC    [RO] source node address of current RX entry
//   0x14 CTRL     [RW] bit0=irq_enable, bit1=clear_rx_overflow (write-1-clear)
// ----------------------------------------------------------------------------
// Simple request/ack peripheral interface, matching the style of uart/timer.
// The SEND write only acks when the NoC egress has credit, so software can poll
// STATUS.tx_ready if it wants a non-blocking path.
// ============================================================================

module mailbox_noc
    import noc_pkg::*;
#(
    parameter logic [7:0] NODE_ADDR     = 8'h00,
    parameter logic [7:0] RESET_TX_DEST = 8'h00,
    parameter int unsigned RX_DEPTH     = 16
)(
    input  logic        clk,
    input  logic        rst_n,

    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack,
    output logic        irq,

    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd
);

    localparam logic [5:0] REG_TXDATA = 6'h00;
    localparam logic [5:0] REG_TXDEST = 6'h04;
    localparam logic [5:0] REG_STATUS = 6'h08;
    localparam logic [5:0] REG_RXDATA = 6'h0C;
    localparam logic [5:0] REG_RXSRC  = 6'h10;
    localparam logic [5:0] REG_CTRL   = 6'h14;

    logic [7:0]  tx_dest_reg;
    logic        irq_enable_reg;
    logic        rx_valid_reg;
    logic [31:0] rx_data_reg;
    logic [7:0]  rx_src_reg;
    logic        rx_overflow_reg;
    logic [31:0] rx_data_fifo [0:RX_DEPTH-1];
    logic [7:0]  rx_src_fifo  [0:RX_DEPTH-1];
    logic [$clog2(RX_DEPTH)-1:0] rx_wr_ptr;
    logic [$clog2(RX_DEPTH)-1:0] rx_rd_ptr;
    logic [$clog2(RX_DEPTH+1)-1:0] rx_count;

    logic [5:0] reg_off;
    logic       is_send_req;
    logic       tx_ready;
    logic       rx_pop;
    logic       rx_push;
    logic       rx_can_accept;
    logic       rx_full;

    assign reg_off    = addr[5:0];
    assign tx_ready   = noc_tx_bwd.credit[0];
    assign is_send_req = req && we && (reg_off == REG_TXDATA);
    assign rx_valid_reg = (rx_count != 0);
    assign rx_full      = (rx_count == $bits(rx_count)'(RX_DEPTH));
    assign rx_can_accept = !rx_full || rx_pop;
    assign rx_push      = noc_rx.valid && rx_can_accept;
    assign rx_pop       = req && ack && !we && (reg_off == REG_RXDATA) && rx_valid_reg;
    assign rx_data_reg  = rx_valid_reg ? rx_data_fifo[rx_rd_ptr] : 32'h0;
    assign rx_src_reg   = rx_valid_reg ? rx_src_fifo[rx_rd_ptr] : 8'h00;

    always_comb begin
        case (reg_off)
            REG_TXDEST: rdata = {24'h0, tx_dest_reg};
            REG_STATUS: rdata = {28'h0, irq, rx_overflow_reg, tx_ready, rx_valid_reg};
            REG_RXDATA: rdata = rx_data_reg;
            REG_RXSRC : rdata = {24'h0, rx_src_reg};
            REG_CTRL  : rdata = {31'h0, irq_enable_reg};
            default   : rdata = 32'h0;
        endcase
    end

    assign ack = req && ((reg_off != REG_TXDATA) || tx_ready);
    assign irq = irq_enable_reg && rx_valid_reg;

    assign noc_tx.valid          = is_send_req && tx_ready;
    assign noc_tx.flit.flit_type = FLIT_SINGLE;
    assign noc_tx.flit.src_addr  = NODE_ADDR;
    assign noc_tx.flit.dst_addr  = tx_dest_reg;
    assign noc_tx.flit.payload   = {79'b0, wdata};
    assign noc_tx.vc_id          = 2'b01;

    assign noc_rx_bwd.credit = {NUM_VC{rx_can_accept}};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_dest_reg     <= RESET_TX_DEST;
            irq_enable_reg  <= 1'b0;
            rx_overflow_reg <= 1'b0;
            rx_wr_ptr       <= '0;
            rx_rd_ptr       <= '0;
            rx_count        <= '0;
        end else begin
            if (rx_push) begin
                rx_data_fifo[rx_wr_ptr] <= noc_rx.flit.payload[31:0];
                rx_src_fifo[rx_wr_ptr]  <= noc_rx.flit.src_addr;
                rx_wr_ptr               <= rx_wr_ptr + 1'b1;
            end else if (noc_rx.valid) begin
                rx_overflow_reg <= 1'b1;
            end

            if (req && ack && we) begin
                case (reg_off)
                    REG_TXDEST: tx_dest_reg <= wdata[7:0];
                    REG_CTRL: begin
                        irq_enable_reg <= wdata[0];
                        if (wdata[1])
                            rx_overflow_reg <= 1'b0;
                    end
                    default: begin
                    end
                endcase
            end

            if (rx_pop)
                rx_rd_ptr <= rx_rd_ptr + 1'b1;

            case ({rx_push, rx_pop})
                2'b10: rx_count <= rx_count + 1'b1;
                2'b01: rx_count <= rx_count - 1'b1;
                default: begin
                end
            endcase
        end
    end

endmodule
