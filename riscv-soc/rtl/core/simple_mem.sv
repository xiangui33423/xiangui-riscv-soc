// ============================================================================
// Simple Memory Model for RV64 CPU Testing
// ============================================================================

module simple_mem #(
    parameter MEM_SIZE = 65536  // 64KB
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [63:0] araddr,
    input  logic        arvalid,
    output logic        arready,
    output logic [127:0] rdata,
    output logic        rvalid,
    input  logic        rready,

    input  logic [63:0] awaddr,
    input  logic        awvalid,
    output logic        awready,
    input  logic [127:0] wdata,
    input  logic        wvalid,
    output logic        wready,
    output logic        bvalid,
    input  logic        bready
);

    logic [7:0] mem [MEM_SIZE];
    logic [15:0] rd_addr_reg;

    typedef enum logic [1:0] {RD_IDLE, RD_DATA} rd_state_e;
    typedef enum logic [1:0] {WR_IDLE, WR_DATA, WR_RESP} wr_state_e;
    rd_state_e rd_state;
    wr_state_e wr_state;

    // Read FSM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_state <= RD_IDLE;
            rd_addr_reg <= 16'h0;
        end else begin
            case (rd_state)
                RD_IDLE: if (arvalid) begin
                    rd_addr_reg <= araddr[15:0];
                    rd_state <= RD_DATA;
                end
                RD_DATA: if (rready) rd_state <= RD_IDLE;
                default: rd_state <= RD_IDLE;
            endcase
        end
    end

    assign arready = (rd_state == RD_IDLE);
    assign rvalid = (rd_state == RD_DATA);
    assign rdata = {mem[rd_addr_reg+15], mem[rd_addr_reg+14], mem[rd_addr_reg+13], mem[rd_addr_reg+12],
                    mem[rd_addr_reg+11], mem[rd_addr_reg+10], mem[rd_addr_reg+9], mem[rd_addr_reg+8],
                    mem[rd_addr_reg+7], mem[rd_addr_reg+6], mem[rd_addr_reg+5], mem[rd_addr_reg+4],
                    mem[rd_addr_reg+3], mem[rd_addr_reg+2], mem[rd_addr_reg+1], mem[rd_addr_reg]};

    // Write FSM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_state <= WR_IDLE;
        end else begin
            case (wr_state)
                WR_IDLE: if (awvalid) wr_state <= WR_DATA;
                WR_DATA: if (wvalid) begin
                    {mem[awaddr[15:0]+15], mem[awaddr[15:0]+14], mem[awaddr[15:0]+13], mem[awaddr[15:0]+12],
                     mem[awaddr[15:0]+11], mem[awaddr[15:0]+10], mem[awaddr[15:0]+9], mem[awaddr[15:0]+8],
                     mem[awaddr[15:0]+7], mem[awaddr[15:0]+6], mem[awaddr[15:0]+5], mem[awaddr[15:0]+4],
                     mem[awaddr[15:0]+3], mem[awaddr[15:0]+2], mem[awaddr[15:0]+1], mem[awaddr[15:0]]} <= wdata;
                    wr_state <= WR_RESP;
                end
                WR_RESP: if (bready) wr_state <= WR_IDLE;
                default: wr_state <= WR_IDLE;
            endcase
        end
    end

    assign awready = (wr_state == WR_IDLE);
    assign wready = (wr_state == WR_DATA);
    assign bvalid = (wr_state == WR_RESP);

endmodule
