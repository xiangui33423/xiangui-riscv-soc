// ============================================================================
// Host status MMIO peripheral
// ----------------------------------------------------------------------------
// 0x00 STATUS [RW] : software writes completion code/status here
// 0x04 DONE   [RO] : bit0 indicates STATUS has been written at least once
// ============================================================================

module host_status_mmio (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack,
    output logic        done,
    output logic [31:0] status
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            status <= 32'h0;
            done   <= 1'b0;
        end else if (req && we && (addr[3:0] == 4'h0)) begin
            status <= wdata;
            done   <= 1'b1;
        end
    end

    assign rdata = (addr[3:0] == 4'h4) ? {31'h0, done} : status;
    assign ack   = req;

endmodule
