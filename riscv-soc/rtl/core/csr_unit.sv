// ============================================================================
// CSR Unit - Minimal M/S privilege support for RV64 Linux bring-up
// ----------------------------------------------------------------------------
// Implemented CSRs:
//   Machine:    mstatus, misa, medeleg, mideleg, mie, mtvec,
//               mscratch, mepc, mcause, mtval, mip
//   Supervisor: sstatus, sie, stvec, sscratch, sepc, scause, stval, sip, satp
//   Read-only:  mvendorid, marchid, mimpid, mhartid
//
// Implemented behavior:
//   - M/S/U privilege tracking (reset in M-mode)
//   - trap routing via medeleg / mideleg
//   - machine/supervisor trap entry bookkeeping
//   - MRET / SRET return path
//   - basic machine/supervisor interrupt prioritization
// ============================================================================

module csr_unit #(
    parameter logic [63:0] HART_ID = 64'h0
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [11:0] csr_addr,
    input  logic [63:0] csr_wdata,
    input  logic [1:0]  csr_cmd,
    output logic [63:0] csr_rdata,

    input  logic        timer_irq,
    input  logic        external_irq,
    input  logic        software_irq,

    input  logic        trap_enter,
    input  logic [63:0] trap_pc,
    input  logic [63:0] trap_cause,
    input  logic [63:0] trap_tval,
    input  logic        mret,
    input  logic        sret,

    output logic        irq_pending,
    output logic [63:0] irq_cause,
    output logic [63:0] trap_vector,
    output logic [63:0] trap_return_pc,
    output logic [63:0] mepc_value,
    output logic [63:0] satp_value,
    output logic [1:0]  current_priv,
    output logic [1:0]  mem_priv
);

    localparam logic [1:0] CSR_CMD_NONE  = 2'b00;
    localparam logic [1:0] CSR_CMD_WRITE = 2'b01;
    localparam logic [1:0] CSR_CMD_SET   = 2'b10;
    localparam logic [1:0] CSR_CMD_CLEAR = 2'b11;

    localparam logic [1:0] PRIV_U = 2'b00;
    localparam logic [1:0] PRIV_S = 2'b01;
    localparam logic [1:0] PRIV_M = 2'b11;

    localparam logic [11:0] CSR_SSTATUS  = 12'h100;
    localparam logic [11:0] CSR_SIE      = 12'h104;
    localparam logic [11:0] CSR_STVEC    = 12'h105;
    localparam logic [11:0] CSR_SSCRATCH = 12'h140;
    localparam logic [11:0] CSR_SEPC     = 12'h141;
    localparam logic [11:0] CSR_SCAUSE   = 12'h142;
    localparam logic [11:0] CSR_STVAL    = 12'h143;
    localparam logic [11:0] CSR_SIP      = 12'h144;
    localparam logic [11:0] CSR_SATP     = 12'h180;

    localparam logic [11:0] CSR_MSTATUS  = 12'h300;
    localparam logic [11:0] CSR_MISA     = 12'h301;
    localparam logic [11:0] CSR_MEDELEG  = 12'h302;
    localparam logic [11:0] CSR_MIDELEG  = 12'h303;
    localparam logic [11:0] CSR_MIE      = 12'h304;
    localparam logic [11:0] CSR_MTVEC    = 12'h305;
    localparam logic [11:0] CSR_MSCRATCH = 12'h340;
    localparam logic [11:0] CSR_MEPC     = 12'h341;
    localparam logic [11:0] CSR_MCAUSE   = 12'h342;
    localparam logic [11:0] CSR_MTVAL    = 12'h343;
    localparam logic [11:0] CSR_MIP      = 12'h344;
    localparam logic [11:0] CSR_MCYCLE   = 12'hB00;
    localparam logic [11:0] CSR_MINSTRET = 12'hB02;
    localparam logic [11:0] CSR_CYCLE    = 12'hC00;
    localparam logic [11:0] CSR_TIME     = 12'hC01;
    localparam logic [11:0] CSR_INSTRET  = 12'hC02;
    localparam logic [11:0] CSR_MVENDORID= 12'hF11;
    localparam logic [11:0] CSR_MARCHID  = 12'hF12;
    localparam logic [11:0] CSR_MIMPID   = 12'hF13;
    localparam logic [11:0] CSR_MHARTID  = 12'hF14;

    localparam int MSTATUS_SIE_BIT   = 1;
    localparam int MSTATUS_MIE_BIT   = 3;
    localparam int MSTATUS_SPIE_BIT  = 5;
    localparam int MSTATUS_MPIE_BIT  = 7;
    localparam int MSTATUS_SPP_BIT   = 8;
    localparam int MSTATUS_MPP_LSB   = 11;
    localparam int MSTATUS_MPP_MSB   = 12;
    localparam int MSTATUS_MPRV_BIT  = 17;
    localparam int MSTATUS_SUM_BIT   = 18;
    localparam int MSTATUS_MXR_BIT   = 19;
    localparam int MSTATUS_UXL_LSB   = 32;
    localparam int MSTATUS_UXL_MSB   = 33;

    localparam int MIP_SSIP_BIT      = 1;
    localparam int MIP_MSIP_BIT      = 3;
    localparam int MIP_STIP_BIT      = 5;
    localparam int MIP_MTIP_BIT      = 7;
    localparam int MIP_SEIP_BIT      = 9;
    localparam int MIP_MEIP_BIT      = 11;

    localparam logic [63:0] MISA_RV64IMASU =
        (64'h2 << 62) |
        (64'h1 << 0)  |
        (64'h1 << 12) |
        (64'h1 << 20) |
        (64'h1 << 18) |
        (64'h1 << 8);

    localparam logic [63:0] SSTATUS_MASK =
        (64'h1 << MSTATUS_SIE_BIT) |
        (64'h1 << MSTATUS_SPIE_BIT) |
        (64'h1 << MSTATUS_SPP_BIT) |
        (64'h1 << MSTATUS_SUM_BIT) |
        (64'h1 << MSTATUS_MXR_BIT) |
        (64'h3 << MSTATUS_UXL_LSB);

    localparam logic [63:0] SIE_MASK =
        (64'h1 << MIP_SSIP_BIT) |
        (64'h1 << MIP_STIP_BIT) |
        (64'h1 << MIP_SEIP_BIT);

    localparam logic [63:0] SIP_MASK = SIE_MASK;

    localparam logic [63:0] IRQ_CAUSE_SSIP = 64'h8000_0000_0000_0001;
    localparam logic [63:0] IRQ_CAUSE_MSIP = 64'h8000_0000_0000_0003;
    localparam logic [63:0] IRQ_CAUSE_STIP = 64'h8000_0000_0000_0005;
    localparam logic [63:0] IRQ_CAUSE_MTIP = 64'h8000_0000_0000_0007;
    localparam logic [63:0] IRQ_CAUSE_SEIP = 64'h8000_0000_0000_0009;
    localparam logic [63:0] IRQ_CAUSE_MEIP = 64'h8000_0000_0000_000B;

    logic [63:0] mstatus, medeleg, mideleg, mie, mtvec, mscratch, mepc, mcause, mtval;
    logic [63:0] stvec, sscratch, sepc, scause, stval, satp;
    logic [63:0] mip;
    logic [63:0] time_counter;
    logic [63:0] csr_wvalue;
    logic [1:0]  priv_mode_q;
    logic [63:0] satp_wvalue;
    logic        ssip_sw_q;
    logic        msip_sw_q;

    logic [63:0] mtvec_base, stvec_base;
    logic        trap_to_s;
    logic [63:0] trap_vector_m, trap_vector_s;
    logic        m_irq_pending, s_irq_pending;
    logic [63:0] m_irq_cause, s_irq_cause;
    logic        trap_is_interrupt;
    logic [5:0]  trap_code;
    logic [63:0] sstatus_view, sie_view, sip_view;

    assign current_priv = priv_mode_q;
    assign mem_priv =
        ((priv_mode_q == PRIV_M) && mstatus[MSTATUS_MPRV_BIT]) ?
        mstatus[MSTATUS_MPP_MSB:MSTATUS_MPP_LSB] :
        priv_mode_q;
    assign satp_wvalue =
        ((csr_wvalue[63:60] == 4'h0) || (csr_wvalue[63:60] == 4'h8)) ?
        csr_wvalue :
        satp;

    always_comb begin
        mip = 64'h0;
        mip[MIP_SSIP_BIT] = software_irq | ssip_sw_q;
        mip[MIP_MSIP_BIT] = software_irq | msip_sw_q;
        mip[MIP_STIP_BIT] = timer_irq;
        mip[MIP_MTIP_BIT] = timer_irq;
        mip[MIP_SEIP_BIT] = external_irq;
        mip[MIP_MEIP_BIT] = external_irq;
    end

    assign sstatus_view = mstatus & SSTATUS_MASK;
    assign sie_view = mie & SIE_MASK;
    assign sip_view = mip & SIP_MASK;

    always_comb begin
        m_irq_pending = 1'b0;
        m_irq_cause = 64'h0;

        if (mip[MIP_MEIP_BIT] && mie[MIP_MEIP_BIT] && !mideleg[MIP_MEIP_BIT] &&
            ((priv_mode_q != PRIV_M) || mstatus[MSTATUS_MIE_BIT])) begin
            m_irq_pending = 1'b1;
            m_irq_cause = IRQ_CAUSE_MEIP;
        end else if (mip[MIP_MSIP_BIT] && mie[MIP_MSIP_BIT] && !mideleg[MIP_MSIP_BIT] &&
                     ((priv_mode_q != PRIV_M) || mstatus[MSTATUS_MIE_BIT])) begin
            m_irq_pending = 1'b1;
            m_irq_cause = IRQ_CAUSE_MSIP;
        end else if (mip[MIP_MTIP_BIT] && mie[MIP_MTIP_BIT] && !mideleg[MIP_MTIP_BIT] &&
                     ((priv_mode_q != PRIV_M) || mstatus[MSTATUS_MIE_BIT])) begin
            m_irq_pending = 1'b1;
            m_irq_cause = IRQ_CAUSE_MTIP;
        end
    end

    always_comb begin
        s_irq_pending = 1'b0;
        s_irq_cause = 64'h0;

        if ((priv_mode_q != PRIV_M) && mip[MIP_SEIP_BIT] && mie[MIP_SEIP_BIT] && mideleg[MIP_SEIP_BIT] &&
            ((priv_mode_q == PRIV_U) || mstatus[MSTATUS_SIE_BIT])) begin
            s_irq_pending = 1'b1;
            s_irq_cause = IRQ_CAUSE_SEIP;
        end else if ((priv_mode_q != PRIV_M) && mip[MIP_SSIP_BIT] && mie[MIP_SSIP_BIT] && mideleg[MIP_SSIP_BIT] &&
                     ((priv_mode_q == PRIV_U) || mstatus[MSTATUS_SIE_BIT])) begin
            s_irq_pending = 1'b1;
            s_irq_cause = IRQ_CAUSE_SSIP;
        end else if ((priv_mode_q != PRIV_M) && mip[MIP_STIP_BIT] && mie[MIP_STIP_BIT] && mideleg[MIP_STIP_BIT] &&
                     ((priv_mode_q == PRIV_U) || mstatus[MSTATUS_SIE_BIT])) begin
            s_irq_pending = 1'b1;
            s_irq_cause = IRQ_CAUSE_STIP;
        end
    end

    assign irq_pending = m_irq_pending || s_irq_pending;
    assign irq_cause = m_irq_pending ? m_irq_cause : s_irq_cause;

    assign trap_is_interrupt = trap_cause[63];
    assign trap_code = trap_cause[5:0];
    assign trap_to_s =
        (priv_mode_q != PRIV_M) &&
        (trap_is_interrupt ? mideleg[trap_code] : medeleg[trap_code]);

    assign mtvec_base = {mtvec[63:2], 2'b00};
    assign stvec_base = {stvec[63:2], 2'b00};

    assign trap_vector_m =
        ((trap_cause[63] == 1'b1) && (mtvec[1:0] == 2'b01)) ?
        (mtvec_base + ({1'b0, trap_cause[62:0]} << 2)) :
        mtvec_base;

    assign trap_vector_s =
        ((trap_cause[63] == 1'b1) && (stvec[1:0] == 2'b01)) ?
        (stvec_base + ({1'b0, trap_cause[62:0]} << 2)) :
        stvec_base;

    assign trap_vector = trap_to_s ? trap_vector_s : trap_vector_m;
    assign trap_return_pc = mret ? mepc : sepc;
    assign mepc_value  = mepc;
    assign satp_value  = satp;

    always_comb begin
        case (csr_addr)
            CSR_SSTATUS : csr_rdata = sstatus_view;
            CSR_SIE     : csr_rdata = sie_view;
            CSR_STVEC   : csr_rdata = stvec;
            CSR_SSCRATCH: csr_rdata = sscratch;
            CSR_SEPC    : csr_rdata = sepc;
            CSR_SCAUSE  : csr_rdata = scause;
            CSR_STVAL   : csr_rdata = stval;
            CSR_SIP     : csr_rdata = sip_view;
            CSR_SATP    : csr_rdata = satp;
            CSR_MSTATUS : csr_rdata = mstatus;
            CSR_MISA    : csr_rdata = MISA_RV64IMASU;
            CSR_MEDELEG : csr_rdata = medeleg;
            CSR_MIDELEG : csr_rdata = mideleg;
            CSR_MIE     : csr_rdata = mie;
            CSR_MTVEC   : csr_rdata = mtvec;
            CSR_MSCRATCH: csr_rdata = mscratch;
            CSR_MEPC    : csr_rdata = mepc;
            CSR_MCAUSE  : csr_rdata = mcause;
            CSR_MTVAL   : csr_rdata = mtval;
            CSR_MIP     : csr_rdata = mip;
            CSR_MCYCLE,
            CSR_CYCLE,
            CSR_TIME    : csr_rdata = time_counter;
            CSR_MINSTRET,
            CSR_INSTRET : csr_rdata = 64'h0;
            CSR_MVENDORID,
            CSR_MARCHID,
            CSR_MIMPID,
            CSR_MHARTID : csr_rdata = HART_ID;
            default     : csr_rdata = 64'h0;
        endcase
    end

    always_comb begin
        case (csr_cmd)
            CSR_CMD_WRITE: csr_wvalue = csr_wdata;
            CSR_CMD_SET  : csr_wvalue = csr_rdata | csr_wdata;
            CSR_CMD_CLEAR: csr_wvalue = csr_rdata & ~csr_wdata;
            default      : csr_wvalue = csr_rdata;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mstatus  <= (64'h2 << MSTATUS_UXL_LSB);
            medeleg  <= 64'h0;
            mideleg  <= 64'h0;
            mie      <= 64'h0;
            mtvec    <= 64'h0;
            mscratch <= 64'h0;
            mepc     <= 64'h0;
            mcause   <= 64'h0;
            mtval    <= 64'h0;
            stvec    <= 64'h0;
            sscratch <= 64'h0;
            sepc     <= 64'h0;
            scause   <= 64'h0;
            stval    <= 64'h0;
            satp     <= 64'h0;
            time_counter <= 64'h0;
            ssip_sw_q <= 1'b0;
            msip_sw_q <= 1'b0;
            priv_mode_q <= PRIV_M;
        end else begin
            time_counter <= time_counter + 64'd1;
            if (trap_enter) begin
                if (trap_to_s) begin
                    sepc <= trap_pc;
                    scause <= trap_cause;
                    stval <= trap_tval;
                    mstatus[MSTATUS_SPIE_BIT] <= mstatus[MSTATUS_SIE_BIT];
                    mstatus[MSTATUS_SIE_BIT]  <= 1'b0;
                    mstatus[MSTATUS_SPP_BIT]  <= (priv_mode_q != PRIV_U);
                    priv_mode_q <= PRIV_S;
                end else begin
                    mepc <= trap_pc;
                    mcause <= trap_cause;
                    mtval <= trap_tval;
                    mstatus[MSTATUS_MPIE_BIT] <= mstatus[MSTATUS_MIE_BIT];
                    mstatus[MSTATUS_MIE_BIT]  <= 1'b0;
                    mstatus[MSTATUS_MPP_MSB:MSTATUS_MPP_LSB] <= priv_mode_q;
                    priv_mode_q <= PRIV_M;
                end
            end else if (mret) begin
                priv_mode_q <= mstatus[MSTATUS_MPP_MSB:MSTATUS_MPP_LSB];
                mstatus[MSTATUS_MIE_BIT]  <= mstatus[MSTATUS_MPIE_BIT];
                mstatus[MSTATUS_MPIE_BIT] <= 1'b1;
                mstatus[MSTATUS_MPP_MSB:MSTATUS_MPP_LSB] <= PRIV_U;
            end else if (sret) begin
                priv_mode_q <= mstatus[MSTATUS_SPP_BIT] ? PRIV_S : PRIV_U;
                mstatus[MSTATUS_SIE_BIT]  <= mstatus[MSTATUS_SPIE_BIT];
                mstatus[MSTATUS_SPIE_BIT] <= 1'b1;
                mstatus[MSTATUS_SPP_BIT]  <= 1'b0;
            end else begin
                case (csr_cmd)
                    CSR_CMD_NONE: begin
                    end
                    default: begin
                        case (csr_addr)
                            CSR_SSTATUS : mstatus  <= (mstatus & ~SSTATUS_MASK) | (csr_wvalue & SSTATUS_MASK);
                            CSR_SIE     : mie      <= (mie & ~SIE_MASK) | (csr_wvalue & SIE_MASK);
                            CSR_STVEC   : stvec    <= csr_wvalue;
                            CSR_SSCRATCH: sscratch <= csr_wvalue;
                            CSR_SEPC    : sepc     <= csr_wvalue;
                            CSR_SCAUSE  : scause   <= csr_wvalue;
                            CSR_STVAL   : stval    <= csr_wvalue;
                            CSR_SIP     : ssip_sw_q <= csr_wvalue[MIP_SSIP_BIT];
                            CSR_SATP    : satp     <= satp_wvalue;
                            CSR_MSTATUS : mstatus  <= csr_wvalue;
                            CSR_MEDELEG : medeleg  <= csr_wvalue;
                            CSR_MIDELEG : mideleg  <= csr_wvalue;
                            CSR_MIE     : mie      <= csr_wvalue;
                            CSR_MTVEC   : mtvec    <= csr_wvalue;
                            CSR_MSCRATCH: mscratch <= csr_wvalue;
                            CSR_MEPC    : mepc     <= csr_wvalue;
                            CSR_MCAUSE  : mcause   <= csr_wvalue;
                            CSR_MTVAL   : mtval    <= csr_wvalue;
                            CSR_MIP     : begin
                                ssip_sw_q <= csr_wvalue[MIP_SSIP_BIT];
                                msip_sw_q <= csr_wvalue[MIP_MSIP_BIT];
                            end
                            default: begin
                            end
                        endcase
                    end
                endcase
            end
        end
    end

endmodule
