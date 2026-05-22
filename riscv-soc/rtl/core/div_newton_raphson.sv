`ifndef DIV_NEWTON_RAPHSON_SV
`define DIV_NEWTON_RAPHSON_SV

// ============================================================================
// Generic Divider (Newton-Raphson Reciprocal)
// ============================================================================
// Description:
//   - Multi-cycle divider for DIV/DIVU/REM/REMU style operations
//   - Uses reciprocal LUT + Newton-Raphson refinements on normalized divisor
//   - Returns exact quotient/remainder with bounded final correction steps
//   - Default configuration keeps RV32 behavior unchanged
// ============================================================================

module div_newton_raphson #(
    parameter int WIDTH = 32,
    parameter int ITERATIONS = (WIDTH <= 32) ? 2 : 4
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic        is_signed,
    input  logic [WIDTH-1:0] dividend,
    input  logic [WIDTH-1:0] divisor,
    output logic        busy,
    output logic        done,
    output logic [WIDTH-1:0] quotient,
    output logic [WIDTH-1:0] remainder
);

    localparam int FRAC_BITS = WIDTH - 2;
    localparam int SHIFT_W   = $clog2(WIDTH + 1);
    localparam int ITER_W    = (ITERATIONS <= 1) ? 1 : $clog2(ITERATIONS + 1);
    localparam int LUT_BITS  = 6;

    localparam logic [1:0] ST_IDLE  = 2'd0;
    localparam logic [1:0] ST_ITER  = 2'd1;
    localparam logic [1:0] ST_FINAL = 2'd2;

    localparam logic [WIDTH-1:0] TWO_QF  = {{1'b1}, {(WIDTH-1){1'b0}}};
    localparam logic [WIDTH-1:0] ALL_ONES = {WIDTH{1'b1}};
    localparam logic [WIDTH-1:0] MIN_NEG  = {1'b1, {(WIDTH-1){1'b0}}};

    logic [1:0]  state;
    logic [ITER_W-1:0] iter_count_r;
    logic        signed_mode_r;
    logic        q_neg_r;
    logic        r_neg_r;
    logic [WIDTH-1:0] dividend_abs_r;
    logic [WIDTH-1:0] divisor_abs_r;
    logic [WIDTH-1:0] d_norm_r;
    logic [SHIFT_W-1:0] shift_r;
    logic [WIDTH-1:0] recip_r;          // Q2.(WIDTH-2) reciprocal estimate

    // ------------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------------

    function automatic logic [SHIFT_W-1:0] clz_n(input logic [WIDTH-1:0] v);
        integer i;
        begin
            clz_n = SHIFT_W'(WIDTH);
            for (i = WIDTH - 1; i >= 0; i = i - 1) begin
                if (v[i]) begin
                    clz_n = SHIFT_W'((WIDTH - 1) - i);
                    break;
                end
            end
        end
    endfunction

    function automatic logic [31:0] recip_lut_base(input logic [5:0] idx);
        begin
            // Reciprocal seed for normalized divisor v in [1, 2), Q2.30 format.
            // Seed is chosen by bin center; two NR iterations are applied later.
            case (idx)
                6'd0:  recip_lut_base = 32'h3F80FE04;
                6'd1:  recip_lut_base = 32'h3E88CB3D;
                6'd2:  recip_lut_base = 32'h3D980F66;
                6'd3:  recip_lut_base = 32'h3CAE7592;
                6'd4:  recip_lut_base = 32'h3BCBADC8;
                6'd5:  recip_lut_base = 32'h3AEF6CA9;
                6'd6:  recip_lut_base = 32'h3A196B1F;
                6'd7:  recip_lut_base = 32'h3949660B;
                6'd8:  recip_lut_base = 32'h387F1E04;
                6'd9:  recip_lut_base = 32'h37BA5713;
                6'd10: recip_lut_base = 32'h36FAD87C;
                6'd11: recip_lut_base = 32'h36406C81;
                6'd12: recip_lut_base = 32'h358AE036;
                6'd13: recip_lut_base = 32'h34DA034E;
                6'd14: recip_lut_base = 32'h342DA7F3;
                6'd15: recip_lut_base = 32'h3385A29E;
                6'd16: recip_lut_base = 32'h32E1C9F0;
                6'd17: recip_lut_base = 32'h3241F694;
                6'd18: recip_lut_base = 32'h31A6031A;
                6'd19: recip_lut_base = 32'h310DCBE1;
                6'd20: recip_lut_base = 32'h30792EF5;
                6'd21: recip_lut_base = 32'h2FE80BFA;
                6'd22: recip_lut_base = 32'h2F5A4412;
                6'd23: recip_lut_base = 32'h2ECFB9C8;
                6'd24: recip_lut_base = 32'h2E4850FF;
                6'd25: recip_lut_base = 32'h2DC3EED7;
                6'd26: recip_lut_base = 32'h2D4279A3;
                6'd27: recip_lut_base = 32'h2CC3D8D5;
                6'd28: recip_lut_base = 32'h2C47F4EE;
                6'd29: recip_lut_base = 32'h2BCEB772;
                6'd30: recip_lut_base = 32'h2B580AD6;
                6'd31: recip_lut_base = 32'h2AE3DA79;
                6'd32: recip_lut_base = 32'h2A721292;
                6'd33: recip_lut_base = 32'h2A02A02A;
                6'd34: recip_lut_base = 32'h2995710E;
                6'd35: recip_lut_base = 32'h292A73C7;
                6'd36: recip_lut_base = 32'h28C19790;
                6'd37: recip_lut_base = 32'h285ACC4C;
                6'd38: recip_lut_base = 32'h27F6027F;
                6'd39: recip_lut_base = 32'h27932B49;
                6'd40: recip_lut_base = 32'h27323858;
                6'd41: recip_lut_base = 32'h26D31BE8;
                6'd42: recip_lut_base = 32'h2675C8B7;
                6'd43: recip_lut_base = 32'h261A3202;
                6'd44: recip_lut_base = 32'h25C04B81;
                6'd45: recip_lut_base = 32'h2568095A;
                6'd46: recip_lut_base = 32'h25116025;
                6'd47: recip_lut_base = 32'h24BC44E1;
                6'd48: recip_lut_base = 32'h2468ACF1;
                6'd49: recip_lut_base = 32'h24168E19;
                6'd50: recip_lut_base = 32'h23C5DE76;
                6'd51: recip_lut_base = 32'h23769481;
                6'd52: recip_lut_base = 32'h2328A701;
                6'd53: recip_lut_base = 32'h22DC0D13;
                6'd54: recip_lut_base = 32'h2290BE1C;
                6'd55: recip_lut_base = 32'h2246B1CF;
                6'd56: recip_lut_base = 32'h21FDE022;
                6'd57: recip_lut_base = 32'h21B64151;
                6'd58: recip_lut_base = 32'h216FCDD8;
                6'd59: recip_lut_base = 32'h212A7E72;
                6'd60: recip_lut_base = 32'h20E64C15;
                6'd61: recip_lut_base = 32'h20A32FF0;
                6'd62: recip_lut_base = 32'h2061236A;
                6'd63: recip_lut_base = 32'h20202020;
                default: recip_lut_base = 32'h0;
            endcase
        end
    endfunction

    function automatic logic [WIDTH-1:0] recip_seed(input logic [LUT_BITS-1:0] idx);
        logic [31:0] base_seed;
        begin
            base_seed = recip_lut_base(idx);
            if (WIDTH == 32)
                recip_seed = base_seed;
            else
                recip_seed = {{(WIDTH-32){1'b0}}, base_seed} << (FRAC_BITS - 30);
        end
    endfunction

    function automatic logic [WIDTH-1:0] nr_iter(
        input logic [WIDTH-1:0] x_qf,
        input logic [WIDTH-1:0] d_norm
    );
        logic [WIDTH-1:0] v_qf;
        logic [(2*WIDTH)-1:0] mul_vx;
        logic [WIDTH-1:0] t_qf;
        logic [WIDTH-1:0] e_qf;
        logic [(2*WIDTH)-1:0] mul_xe;
        begin
            v_qf = d_norm >> 1;
            mul_vx = v_qf * x_qf;
            t_qf = mul_vx[FRAC_BITS +: WIDTH];
            e_qf = TWO_QF - t_qf; // 2.0 - v*x, Q2.(WIDTH-2)
            mul_xe = x_qf * e_qf;
            nr_iter = mul_xe[FRAC_BITS +: WIDTH];
        end
    endfunction

    assign busy = (state != ST_IDLE);

    // ------------------------------------------------------------------------
    // Main FSM
    // ------------------------------------------------------------------------

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state           <= ST_IDLE;
            iter_count_r    <= '0;
            signed_mode_r   <= 1'b0;
            q_neg_r         <= 1'b0;
            r_neg_r         <= 1'b0;
            dividend_abs_r  <= '0;
            divisor_abs_r   <= '0;
            d_norm_r        <= '0;
            shift_r         <= '0;
            recip_r         <= '0;
            quotient        <= '0;
            remainder       <= '0;
            done            <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (start) begin
                        logic [WIDTH-1:0] dividend_abs_v;
                        logic [WIDTH-1:0] divisor_abs_v;
                        logic [WIDTH-1:0] d_norm_v;
                        logic [SHIFT_W-1:0] shift_v;
                        logic [LUT_BITS-1:0] lut_idx_v;

                        signed_mode_r <= is_signed;
                        q_neg_r <= is_signed && (dividend[WIDTH-1] ^ divisor[WIDTH-1]);
                        r_neg_r <= is_signed && dividend[WIDTH-1];

                        // Division by zero: quotient all-1, remainder = dividend
                        if (divisor == '0) begin
                            quotient  <= ALL_ONES;
                            remainder <= dividend;
                            done      <= 1'b1;
                        end
                        // Signed overflow: INT_MIN / -1
                        else if (is_signed &&
                                 (dividend == MIN_NEG) &&
                                 (divisor  == ALL_ONES)) begin
                            quotient  <= MIN_NEG;
                            remainder <= '0;
                            done      <= 1'b1;
                        end else begin
                            dividend_abs_v = (is_signed && dividend[WIDTH-1]) ? (~dividend + {{(WIDTH-1){1'b0}}, 1'b1}) : dividend;
                            divisor_abs_v  = (is_signed && divisor[WIDTH-1])  ? (~divisor  + {{(WIDTH-1){1'b0}}, 1'b1}) : divisor;

                            shift_v  = clz_n(divisor_abs_v);
                            d_norm_v = divisor_abs_v << shift_v;
                            lut_idx_v = d_norm_v >> (WIDTH - 1 - LUT_BITS);

                            dividend_abs_r <= dividend_abs_v;
                            divisor_abs_r  <= divisor_abs_v;
                            shift_r        <= shift_v;
                            d_norm_r       <= d_norm_v;
                            recip_r        <= recip_seed(lut_idx_v);
                            iter_count_r   <= '0;
                            state          <= (ITERATIONS == 0) ? ST_FINAL : ST_ITER;
                        end
                    end
                end

                ST_ITER: begin
                    recip_r <= nr_iter(recip_r, d_norm_r);
                    if (iter_count_r == ITER_W'(ITERATIONS - 1))
                        state <= ST_FINAL;
                    iter_count_r <= iter_count_r + ITER_W'(1);
                end

                ST_FINAL: begin
                    logic [(2*WIDTH)-1:0] q_est_v;
                    logic [WIDTH-1:0] q_work_v;
                    logic [(2*WIDTH)-1:0] prod_v;
                    logic [(2*WIDTH)-1:0] dividend_ext_v;
                    logic [(2*WIDTH)-1:0] divisor_ext_v;
                    logic [(2*WIDTH)-1:0] rem_v;
                    logic [WIDTH-1:0] q_abs_v;
                    logic [WIDTH-1:0] r_abs_v;
                    logic [WIDTH-1:0] q_out_v;
                    logic [WIDTH-1:0] r_out_v;
                    integer corr_i;

                    q_est_v = ({{WIDTH{1'b0}}, dividend_abs_r} * {{WIDTH{1'b0}}, recip_r}) >>
                              (((2 * WIDTH) - 3) - shift_r);
                    if (q_est_v > {{WIDTH{1'b0}}, ALL_ONES})
                        q_work_v = ALL_ONES;
                    else
                        q_work_v = q_est_v[WIDTH-1:0];

                    dividend_ext_v = {{WIDTH{1'b0}}, dividend_abs_r};
                    divisor_ext_v  = {{WIDTH{1'b0}}, divisor_abs_r};

                    // Two bounded correction steps to enforce exact integer quotient.
                    for (corr_i = 0; corr_i < 4; corr_i = corr_i + 1) begin
                        prod_v = q_work_v * divisor_abs_r;
                        if (prod_v > dividend_ext_v) begin
                            if (q_work_v != '0)
                                q_work_v = q_work_v - {{(WIDTH-1){1'b0}}, 1'b1};
                        end else if ((q_work_v < ALL_ONES) &&
                                     ((prod_v + divisor_ext_v) <= dividend_ext_v)) begin
                            q_work_v = q_work_v + {{(WIDTH-1){1'b0}}, 1'b1};
                        end
                    end

                    q_abs_v = q_work_v;
                    rem_v = dividend_ext_v - (q_work_v * divisor_abs_r);
                    r_abs_v = rem_v[WIDTH-1:0];

                    q_out_v = q_abs_v;
                    r_out_v = r_abs_v;

                    if (signed_mode_r) begin
                        if (q_neg_r) q_out_v = ~q_abs_v + {{(WIDTH-1){1'b0}}, 1'b1};
                        if (r_neg_r) r_out_v = ~r_abs_v + {{(WIDTH-1){1'b0}}, 1'b1};
                    end

                    quotient  <= q_out_v;
                    remainder <= r_out_v;
                    done      <= 1'b1;
                    state     <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule

`endif
