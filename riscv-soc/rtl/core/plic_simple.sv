// ============================================================================
// Minimal PLIC-like external interrupt controller
// ----------------------------------------------------------------------------
// Supports a single interrupt source (source id 1) and two contexts:
//   - machine context
//   - supervisor context
//
// Implemented register subset:
//   0x000004 : priority for source 1
//   0x001000 : pending bits
//   0x002000 : enable bits for machine context
//   0x002080 : enable bits for supervisor context
//   0x200000 : machine threshold
//   0x200004 : machine claim/complete
//   0x201000 : supervisor threshold
//   0x201004 : supervisor claim/complete
//
// The source is level-triggered. Claim moves the source into in-service state;
// complete clears in-service and re-pends the source if the level is still high.
// ============================================================================

module plic_simple #(
    parameter logic [31:0] BASE_ADDR = 32'h6008_0000
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic        we,
    input  logic        req,
    output logic [31:0] rdata,
    output logic        ack,
    input  logic        source_irq,
    output logic        irq
);

    localparam logic [31:0] PRIORITY1_OFF       = 32'h0000_0004;
    localparam logic [31:0] PENDING_OFF         = 32'h0000_1000;
    localparam logic [31:0] ENABLE_M_OFF        = 32'h0000_2000;
    localparam logic [31:0] ENABLE_S_OFF        = 32'h0000_2080;
    localparam logic [31:0] THRESHOLD_M_OFF     = 32'h0020_0000;
    localparam logic [31:0] CLAIM_M_OFF         = 32'h0020_0004;
    localparam logic [31:0] THRESHOLD_S_OFF     = 32'h0020_1000;
    localparam logic [31:0] CLAIM_S_OFF         = 32'h0020_1004;
    localparam logic [31:0] SOURCE1_BIT         = 32'h0000_0002;

    logic [31:0] addr_off;
    logic [31:0] priority1_reg;
    logic [31:0] threshold_m_reg;
    logic [31:0] threshold_s_reg;
    logic        enable_m_reg;
    logic        enable_s_reg;
    logic        pending_reg;
    logic        in_service_reg;

    logic        context_m_irq;
    logic        context_s_irq;
    logic        claim_m_fire;
    logic        claim_s_fire;
    logic        complete_m_fire;
    logic        complete_s_fire;

    assign addr_off = addr - BASE_ADDR;

    assign context_m_irq = pending_reg && enable_m_reg && (priority1_reg > threshold_m_reg);
    assign context_s_irq = pending_reg && enable_s_reg && (priority1_reg > threshold_s_reg);
    assign claim_m_fire = req && !we && (addr_off == CLAIM_M_OFF) && context_m_irq;
    assign claim_s_fire = req && !we && (addr_off == CLAIM_S_OFF) && context_s_irq;
    assign complete_m_fire = req && we && (addr_off == CLAIM_M_OFF) && (wdata == 32'd1);
    assign complete_s_fire = req && we && (addr_off == CLAIM_S_OFF) && (wdata == 32'd1);

    assign irq = context_m_irq || context_s_irq;
    assign ack = req;

    always_comb begin
        case (addr_off)
            PRIORITY1_OFF:   rdata = priority1_reg;
            PENDING_OFF:     rdata = pending_reg ? SOURCE1_BIT : 32'h0;
            ENABLE_M_OFF:    rdata = enable_m_reg ? SOURCE1_BIT : 32'h0;
            ENABLE_S_OFF:    rdata = enable_s_reg ? SOURCE1_BIT : 32'h0;
            THRESHOLD_M_OFF: rdata = threshold_m_reg;
            CLAIM_M_OFF:     rdata = context_m_irq ? 32'd1 : 32'd0;
            THRESHOLD_S_OFF: rdata = threshold_s_reg;
            CLAIM_S_OFF:     rdata = context_s_irq ? 32'd1 : 32'd0;
            default:         rdata = 32'h0;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            priority1_reg   <= 32'h0;
            threshold_m_reg <= 32'h0;
            threshold_s_reg <= 32'h0;
            enable_m_reg    <= 1'b0;
            enable_s_reg    <= 1'b0;
            pending_reg     <= 1'b0;
            in_service_reg  <= 1'b0;
        end else begin
            if (source_irq && !pending_reg && !in_service_reg)
                pending_reg <= 1'b1;

            if (req && we) begin
                case (addr_off)
                    PRIORITY1_OFF:   priority1_reg <= {29'h0, wdata[2:0]};
                    ENABLE_M_OFF:    enable_m_reg <= wdata[1];
                    ENABLE_S_OFF:    enable_s_reg <= wdata[1];
                    THRESHOLD_M_OFF: threshold_m_reg <= {29'h0, wdata[2:0]};
                    THRESHOLD_S_OFF: threshold_s_reg <= {29'h0, wdata[2:0]};
                    default: begin
                    end
                endcase
            end

            if (claim_m_fire || claim_s_fire) begin
                pending_reg <= 1'b0;
                in_service_reg <= 1'b1;
            end

            if ((complete_m_fire || complete_s_fire) && in_service_reg) begin
                in_service_reg <= 1'b0;
            end
        end
    end

endmodule
