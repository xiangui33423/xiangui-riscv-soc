// CPU-NoC Integration Wrapper
module cpu_noc_system #(
    parameter int NODE_ID = 0
)(
    input  logic clk,
    input  logic rst_n,

    // NoC interface
    output logic [127:0] noc_tx_data,
    output logic         noc_tx_valid,
    output logic [7:0]   noc_tx_dest,
    input  logic         noc_tx_ready,

    input  logic [127:0] noc_rx_data,
    input  logic         noc_rx_valid,
    output logic         noc_rx_ready
);

    // CPU memory interfaces
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic        imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic [127:0] imem_rdata;
    logic        dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic [127:0] dmem_rdata;
    logic        dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready;
    logic [127:0] dmem_wdata;
    logic        dmem_bvalid, dmem_bready;

    // CPU instance
    rv64_superscalar_6stage cpu (
        .clk(clk),
        .rst_n(rst_n),
        .imem_araddr(imem_araddr),
        .imem_arvalid(imem_arvalid),
        .imem_arready(imem_arready),
        .imem_rdata(imem_rdata),
        .imem_rvalid(imem_rvalid),
        .imem_rready(imem_rready),
        .dmem_araddr(dmem_araddr),
        .dmem_arvalid(dmem_arvalid),
        .dmem_arready(dmem_arready),
        .dmem_rdata(dmem_rdata),
        .dmem_rvalid(dmem_rvalid),
        .dmem_rready(dmem_rready),
        .dmem_awaddr(dmem_awaddr),
        .dmem_awvalid(dmem_awvalid),
        .dmem_awready(dmem_awready),
        .dmem_wdata(dmem_wdata),
        .dmem_wvalid(dmem_wvalid),
        .dmem_wready(dmem_wready),
        .dmem_bvalid(dmem_bvalid),
        .dmem_bready(dmem_bready)
    );

    // Simple memory for instruction (local)
    logic [127:0] imem [0:1023];

    always_ff @(posedge clk) begin
        if (imem_arvalid && imem_arready) begin
            imem_rdata <= imem[imem_araddr[12:4]];
            imem_rvalid <= 1'b1;
        end else if (imem_rready) begin
            imem_rvalid <= 1'b0;
        end
    end

    assign imem_arready = 1'b1;

    // Data memory via NoC
    typedef enum logic [1:0] {
        IDLE, SEND_REQ, WAIT_RESP
    } state_t;

    state_t state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            noc_tx_valid <= 1'b0;
            dmem_arready <= 1'b0;
            dmem_awready <= 1'b0;
            dmem_wready <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    if (dmem_arvalid && noc_tx_ready) begin
                        noc_tx_data <= {64'h0, dmem_araddr};
                        noc_tx_dest <= 8'h01; // Target node
                        noc_tx_valid <= 1'b1;
                        state <= SEND_REQ;
                    end
                end

                SEND_REQ: begin
                    noc_tx_valid <= 1'b0;
                    state <= WAIT_RESP;
                end

                WAIT_RESP: begin
                    if (noc_rx_valid) begin
                        dmem_rdata <= noc_rx_data;
                        dmem_rvalid <= 1'b1;
                        state <= IDLE;
                    end
                end
            endcase
        end
    end

    assign noc_rx_ready = 1'b1;
    assign dmem_bvalid = 1'b0;

endmodule
