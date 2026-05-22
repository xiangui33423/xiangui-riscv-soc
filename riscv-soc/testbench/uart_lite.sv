// ============================================================================
// Simple UART Lite for simulation
// ============================================================================
// Base address: 0x60000000
// Registers:
//   0x04: TX FIFO (write-only)
//   0x08: Status register (read-only)
//        bit 3: TX FIFO full (always 0 in simulation)

module uart_lite #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
) (
    input  logic                  clk,
    input  logic                  rst_n,

    // AXI4-Lite interface
    input  logic [ADDR_WIDTH-1:0] axi_araddr,
    input  logic [2:0]            axi_arprot,
    input  logic                  axi_arvalid,
    output logic                  axi_arready,
    output logic [DATA_WIDTH-1:0] axi_rdata,
    output logic [1:0]            axi_rresp,
    output logic                  axi_rvalid,
    input  logic                  axi_rready,

    input  logic [ADDR_WIDTH-1:0] axi_awaddr,
    input  logic [2:0]            axi_awprot,
    input  logic                  axi_awvalid,
    output logic                  axi_awready,
    input  logic [DATA_WIDTH-1:0] axi_wdata,
    input  logic [3:0]            axi_wstrb,
    input  logic                  axi_wvalid,
    output logic                  axi_wready,
    output logic [1:0]            axi_bresp,
    output logic                  axi_bvalid,
    input  logic                  axi_bready
);

    // Register addresses (byte offset)
    localparam ADDR_TX_FIFO  = 32'h04;
    localparam ADDR_STATUS   = 32'h08;

    // AXI read logic
    logic ar_handshake;
    logic r_handshake;

    assign ar_handshake = axi_arvalid && axi_arready;
    assign r_handshake = axi_rvalid && axi_rready;

    // Read address channel - always ready
    assign axi_arready = 1'b1;

    // Read data channel
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            axi_rvalid <= 1'b0;
            axi_rdata <= '0;
            axi_rresp <= 2'b00;
        end else begin
            if (ar_handshake) begin
                axi_rvalid <= 1'b1;
                axi_rresp <= 2'b00;  // OKAY

                // Handle reads
                case (axi_araddr[7:0])
                    ADDR_STATUS[7:0]: axi_rdata <= 32'h0;  // TX FIFO never full
                    default: axi_rdata <= 32'h0;
                endcase
            end else if (r_handshake) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

    // AXI write logic
    logic aw_handshake;
    logic w_handshake;
    logic b_handshake;

    assign aw_handshake = axi_awvalid && axi_awready;
    assign w_handshake = axi_wvalid && axi_wready;
    assign b_handshake = axi_bvalid && axi_bready;

    // Write address channel - always ready
    assign axi_awready = 1'b1;

    // Write data channel - always ready
    assign axi_wready = 1'b1;

    // Store write address for TX FIFO writes
    logic [ADDR_WIDTH-1:0] write_addr;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            write_addr <= '0;
        end else if (aw_handshake) begin
            write_addr <= axi_awaddr;
        end
    end

    // Handle TX FIFO writes
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Nothing to reset
        end else if (w_handshake) begin
            // Write to TX FIFO - output character
            if (write_addr[7:0] == ADDR_TX_FIFO[7:0]) begin
                $write("%c", axi_wdata[7:0]);
                $fflush();
            end
        end
    end

    // Write response channel
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            axi_bvalid <= 1'b0;
            axi_bresp <= 2'b00;
        end else begin
            if (w_handshake) begin
                axi_bvalid <= 1'b1;
                axi_bresp <= 2'b00;  // OKAY
            end else if (b_handshake) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

endmodule
