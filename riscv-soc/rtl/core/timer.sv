// ============================================================================
// CLINT-like local interrupt block
// ----------------------------------------------------------------------------
// Provides a small subset of the standard RISC-V CLINT register map for hart0:
//   0x0000 : msip
//   0x4000 : mtimecmp low
//   0x4004 : mtimecmp high
//   0xBFF8 : mtime low
//   0xBFFC : mtime high
//
// This is sufficient for OpenSBI/Linux-style timer/IPI discovery while still
// remaining very small for simulation.
// ============================================================================

module timer #(
    parameter logic [63:0] MTIME_STEP = 64'd1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack,
    output logic        timer_irq,
    output logic        software_irq
);

    logic [63:0] mtime, mtimecmp;
    logic        msip;

    localparam logic [15:0] MSIP_OFF         = 16'h0000;
    localparam logic [15:0] MTIMECMP_LO_OFF  = 16'h4000;
    localparam logic [15:0] MTIMECMP_HI_OFF  = 16'h4004;
    localparam logic [15:0] MTIME_LO_OFF     = 16'hBFF8;
    localparam logic [15:0] MTIME_HI_OFF     = 16'hBFFC;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mtime <= 64'h0;
            mtimecmp <= 64'hFFFF_FFFF_FFFF_FFFF;
            msip <= 1'b0;
        end else begin
            mtime <= mtime + MTIME_STEP;
            if (req && we) begin
                case (addr[15:0])
                    MSIP_OFF:        msip <= wdata[0];
                    MTIMECMP_LO_OFF: mtimecmp[31:0] <= wdata;
                    MTIMECMP_HI_OFF: mtimecmp[63:32] <= wdata;
                    MTIME_LO_OFF:    mtime[31:0] <= wdata;
                    MTIME_HI_OFF:    mtime[63:32] <= wdata;
                    default: ;
                endcase
            end
        end
    end

    always @(*) begin
        case (addr[15:0])
            MSIP_OFF:        rdata = {31'h0, msip};
            MTIMECMP_LO_OFF: rdata = mtimecmp[31:0];
            MTIMECMP_HI_OFF: rdata = mtimecmp[63:32];
            MTIME_LO_OFF:    rdata = mtime[31:0];
            MTIME_HI_OFF:    rdata = mtime[63:32];
            default:         rdata = 32'h0;
        endcase
    end

    assign ack = req;
    assign timer_irq = (mtime >= mtimecmp);
    assign software_irq = msip;

endmodule
