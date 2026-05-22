// ============================================================================
// UART console MMIO peripheral (ns16550a-like, simulation-friendly)
// ----------------------------------------------------------------------------
// Implemented register layout is compatible with a 32-bit-spaced 8250/16550:
//   0x00 : THR/RBR/DLL
//   0x04 : IER/DLM
//   0x08 : FCR/IIR
//   0x0C : LCR
//   0x10 : MCR
//   0x14 : LSR
//   0x18 : MSR
//   0x1C : SCR
//
// DT can advertise reg-shift = <2>, reg-io-width = <4>, which is what
// OpenSBI's generic 8250 driver expects on many MMIO platforms.
// ============================================================================

module uart_console_mmio #(
    parameter bit ENABLE_CONSOLE_OUTPUT = 1'b1,
    parameter bit FLUSH_CONSOLE_OUTPUT  = 1'b1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack
);

    logic [7:0] ier;
    logic [7:0] dll;
    logic [7:0] dlm;
    logic [7:0] fcr;
    logic [7:0] lcr;
    logic [7:0] mcr;
    logic [7:0] scr;
    logic [7:0] last_tx;

    localparam logic [7:0] REG_RBR_THR_DLL = 8'h00;
    localparam logic [7:0] REG_IER_DLM     = 8'h04;
    localparam logic [7:0] REG_FCR_IIR     = 8'h08;
    localparam logic [7:0] REG_LCR         = 8'h0C;
    localparam logic [7:0] REG_MCR         = 8'h10;
    localparam logic [7:0] REG_LSR         = 8'h14;
    localparam logic [7:0] REG_MSR         = 8'h18;
    localparam logic [7:0] REG_SCR         = 8'h1C;

    localparam logic [7:0] UART_IIR_NO_INT = 8'h01;
    localparam logic [7:0] UART_LSR_TEMT   = 8'h40;
    localparam logic [7:0] UART_LSR_THRE   = 8'h20;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ier     <= 8'h00;
            dll     <= 8'h00;
            dlm     <= 8'h00;
            fcr     <= 8'h00;
            lcr     <= 8'h00;
            mcr     <= 8'h00;
            scr     <= 8'h00;
            last_tx <= 8'h00;
        end else if (req && we) begin
            case (addr[7:0])
                REG_RBR_THR_DLL: begin
                    if (lcr[7]) begin
                        dll <= wdata[7:0];
                    end else begin
                        last_tx <= wdata[7:0];
                        if (ENABLE_CONSOLE_OUTPUT) begin
                            $write("%c", wdata[7:0]);
                            if (FLUSH_CONSOLE_OUTPUT)
                                $fflush();
                        end
                    end
                end
                REG_IER_DLM: begin
                    if (lcr[7])
                        dlm <= wdata[7:0];
                    else
                        ier <= wdata[7:0];
                end
                REG_FCR_IIR: fcr <= wdata[7:0];
                REG_LCR:     lcr <= wdata[7:0];
                REG_MCR:     mcr <= wdata[7:0];
                REG_SCR:     scr <= wdata[7:0];
                default: ;
            endcase
        end
    end

    always @(*) begin
        case (addr[7:0])
            REG_RBR_THR_DLL: rdata = lcr[7] ? {24'h0, dll} : 32'h0000_0000;
            REG_IER_DLM:     rdata = lcr[7] ? {24'h0, dlm} : {24'h0, ier};
            REG_FCR_IIR:     rdata = {24'h0, UART_IIR_NO_INT};
            REG_LCR:         rdata = {24'h0, lcr};
            REG_MCR:         rdata = {24'h0, mcr};
            REG_LSR:         rdata = {24'h0, (UART_LSR_TEMT | UART_LSR_THRE)};
            REG_MSR:         rdata = 32'h0000_0000;
            REG_SCR:         rdata = {24'h0, scr};
            default:         rdata = {24'h0, last_tx};
        endcase
    end

    assign ack = req;

endmodule
