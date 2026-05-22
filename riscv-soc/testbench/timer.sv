// ============================================================================
// Simple Timer for simulation
// ============================================================================
// Base address: 0x60040000
// Registers:
//   0x00: Counter value (read-only, returns clock cycle count)
//   0x08: Control register (write-only, 0=start, 1=stop counter)

module timer #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  inst_commit,  // pulse when an instruction commits at WB
    input  logic                  icache_stall, // pulse each cycle IF is blocked by ICache miss
    input  logic                  dcache_stall, // pulse each cycle pipeline is frozen by DCache miss
    input  logic                  data_stall,   // pulse each cycle stalled by data hazard
    input  logic                  ctrl_flush,   // pulse each cycle IF slot is flushed by control hazard
    input  logic                  muldiv_stall, // pulse each cycle EX is frozen by div/mul
    input  logic                  branch_event, // pulse each cycle a branch resolves in EX
    input  logic                  btb_miss,     // pulse each cycle BTB prediction is wrong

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
    localparam ADDR_COUNTER      = 32'h00;
    localparam ADDR_INST_CNT     = 32'h04;
    localparam ADDR_CONTROL      = 32'h08;
    localparam ADDR_ICACHE_STALL = 32'h0C;
    localparam ADDR_DCACHE_STALL = 32'h10;
    localparam ADDR_DATA_STALL   = 32'h14;
    localparam ADDR_CTRL_FLUSH   = 32'h18;
    localparam ADDR_MULDIV_STALL = 32'h1C;
    localparam ADDR_BRANCH_CNT   = 32'h20;
    localparam ADDR_BTB_MISS     = 32'h24;

    // Counter registers
    logic [DATA_WIDTH-1:0] counter;
    logic [DATA_WIDTH-1:0] inst_counter;
    logic                  counter_enable;
    logic [DATA_WIDTH-1:0] icache_stall_cnt;
    logic [DATA_WIDTH-1:0] dcache_stall_cnt;
    logic [DATA_WIDTH-1:0] data_stall_cnt;
    logic [DATA_WIDTH-1:0] ctrl_flush_cnt;
    logic [DATA_WIDTH-1:0] muldiv_stall_cnt;
    logic [DATA_WIDTH-1:0] branch_cnt;
    logic [DATA_WIDTH-1:0] btb_miss_cnt;

    // Counter logic
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            counter          <= '0;
            inst_counter     <= '0;
            counter_enable   <= 1'b1;  // Start counting by default
            icache_stall_cnt <= '0;
            dcache_stall_cnt <= '0;
            data_stall_cnt   <= '0;
            ctrl_flush_cnt   <= '0;
            muldiv_stall_cnt <= '0;
            branch_cnt       <= '0;
            btb_miss_cnt     <= '0;
        end else begin
            if (counter_enable) begin
                counter <= counter + 1;
                if (inst_commit)   inst_counter     <= inst_counter     + 1;
                if (icache_stall)  icache_stall_cnt <= icache_stall_cnt + 1;
                if (dcache_stall)  dcache_stall_cnt <= dcache_stall_cnt + 1;
                if (data_stall)    data_stall_cnt   <= data_stall_cnt   + 1;
                if (ctrl_flush)    ctrl_flush_cnt   <= ctrl_flush_cnt   + 1;
                if (muldiv_stall)  muldiv_stall_cnt <= muldiv_stall_cnt + 1;
                if (branch_event)  branch_cnt       <= branch_cnt       + 1;
                if (btb_miss)      btb_miss_cnt     <= btb_miss_cnt     + 1;
            end
        end
    end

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
                    ADDR_COUNTER[7:0]:      axi_rdata <= counter;
                    ADDR_INST_CNT[7:0]:     axi_rdata <= inst_counter;
                    ADDR_CONTROL[7:0]:      axi_rdata <= {31'b0, counter_enable};
                    ADDR_ICACHE_STALL[7:0]: axi_rdata <= icache_stall_cnt;
                    ADDR_DCACHE_STALL[7:0]: axi_rdata <= dcache_stall_cnt;
                    ADDR_DATA_STALL[7:0]:   axi_rdata <= data_stall_cnt;
                    ADDR_CTRL_FLUSH[7:0]:   axi_rdata <= ctrl_flush_cnt;
                    ADDR_MULDIV_STALL[7:0]: axi_rdata <= muldiv_stall_cnt;
                    ADDR_BRANCH_CNT[7:0]:   axi_rdata <= branch_cnt;
                    ADDR_BTB_MISS[7:0]:     axi_rdata <= btb_miss_cnt;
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

    // Store write address for control register writes
    logic [ADDR_WIDTH-1:0] write_addr;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            write_addr <= '0;
        end else if (aw_handshake) begin
            write_addr <= axi_awaddr;
        end
    end

    // Handle writes
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // counter_enable already reset above
        end else if (w_handshake) begin
            case (write_addr[7:0])
                // Software uses 0=start and 1=stop.
                ADDR_CONTROL[7:0]: counter_enable <= ~axi_wdata[0];
                default: ;
            endcase
        end
    end

    // Write response channel
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            axi_bvalid <= 1'b0;
            axi_bresp <= 2'b00;
        end else begin
            if (w_handshake && !axi_bvalid) begin
                axi_bvalid <= 1'b1;
                axi_bresp <= 2'b00;  // OKAY
            end else if (b_handshake) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

endmodule
