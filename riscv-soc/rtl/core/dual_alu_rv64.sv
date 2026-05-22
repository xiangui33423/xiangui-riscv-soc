// ============================================================================
// RV64 Dual ALU
// ============================================================================

module dual_alu_rv64 (
    input  logic [63:0] operand_a0,
    input  logic [63:0] operand_b0,
    input  logic [4:0]  alu_op0,
    input  logic        is_32bit_0,
    input  logic        branch_0,
    output logic [63:0] result0,

    input  logic [63:0] operand_a1,
    input  logic [63:0] operand_b1,
    input  logic [4:0]  alu_op1,
    input  logic        is_32bit_1,
    input  logic        branch_1,
    output logic [63:0] result1
);

    localparam logic [4:0] ALU_ADD    = 5'h00;
    localparam logic [4:0] ALU_SLL    = 5'h01;
    localparam logic [4:0] ALU_SLT    = 5'h02;
    localparam logic [4:0] ALU_SLTU   = 5'h03;
    localparam logic [4:0] ALU_XOR    = 5'h04;
    localparam logic [4:0] ALU_SRL    = 5'h05;
    localparam logic [4:0] ALU_OR     = 5'h06;
    localparam logic [4:0] ALU_AND    = 5'h07;
    localparam logic [4:0] ALU_SUB    = 5'h08;
    localparam logic [4:0] ALU_SRA    = 5'h0D;
    localparam logic [4:0] ALU_AUIPC  = 5'h0E;
    localparam logic [4:0] ALU_LUI    = 5'h0F;
    localparam logic [4:0] ALU_MUL    = 5'h10;
    localparam logic [4:0] ALU_MULH   = 5'h11;
    localparam logic [4:0] ALU_MULHSU = 5'h12;
    localparam logic [4:0] ALU_MULHU  = 5'h13;
    localparam logic [4:0] ALU_DIV    = 5'h14;
    localparam logic [4:0] ALU_DIVU   = 5'h15;
    localparam logic [4:0] ALU_REM    = 5'h16;
    localparam logic [4:0] ALU_REMU   = 5'h17;
    localparam logic [4:0] ALU_MULW   = 5'h18;
    localparam logic [4:0] ALU_DIVW   = 5'h19;
    localparam logic [4:0] ALU_DIVUW  = 5'h1A;
    localparam logic [4:0] ALU_REMW   = 5'h1B;
    localparam logic [4:0] ALU_REMUW  = 5'h1C;

    logic [63:0] res0, res1;
    logic [31:0] res0_w, res1_w;

    function automatic logic [63:0] signext32(input logic [31:0] value);
        begin
            signext32 = {{32{value[31]}}, value};
        end
    endfunction

    function automatic logic [63:0] mulh_ss(input logic [63:0] a, input logic [63:0] b);
        logic signed [127:0] product;
        begin
            product = $signed(a) * $signed(b);
            mulh_ss = product[127:64];
        end
    endfunction

    function automatic logic [63:0] mulh_su(input logic [63:0] a, input logic [63:0] b);
        logic signed [64:0] a_ext;
        logic signed [64:0] b_ext;
        logic signed [129:0] product;
        begin
            a_ext = {a[63], a};
            b_ext = {1'b0, b};
            product = a_ext * b_ext;
            mulh_su = product[127:64];
        end
    endfunction

    function automatic logic [63:0] mulh_uu(input logic [63:0] a, input logic [63:0] b);
        logic [127:0] product;
        begin
            product = a * b;
            mulh_uu = product[127:64];
        end
    endfunction

    function automatic logic [31:0] mulw_32(input logic [31:0] a, input logic [31:0] b);
        logic signed [63:0] product;
        begin
            product = $signed(a) * $signed(b);
            mulw_32 = product[31:0];
        end
    endfunction

    function automatic logic [63:0] compute_res(
        input logic [63:0] operand_a,
        input logic [63:0] operand_b,
        input logic [4:0]  alu_op,
        input logic        branch
    );
        begin
            if (branch) begin
                case (alu_op)
                    ALU_ADD:  compute_res = (operand_a == operand_b) ? 64'h1 : 64'h0;  // BEQ
                    ALU_SLL:  compute_res = (operand_a != operand_b) ? 64'h1 : 64'h0;  // BNE
                    ALU_SLT:  compute_res = ($signed(operand_a) < $signed(operand_b)) ? 64'h1 : 64'h0;  // BLT
                    ALU_SLTU: compute_res = (operand_a < operand_b) ? 64'h1 : 64'h0;  // BLTU
                    ALU_SRL:  compute_res = ($signed(operand_a) >= $signed(operand_b)) ? 64'h1 : 64'h0;  // BGE
                    ALU_AND:  compute_res = (operand_a >= operand_b) ? 64'h1 : 64'h0;  // BGEU
                    default:  compute_res = 64'h0;
                endcase
            end else begin
                case (alu_op)
                    ALU_ADD:    compute_res = operand_a + operand_b;  // ADD/ADDI
                    ALU_SUB:    compute_res = operand_a - operand_b;  // SUB
                    ALU_XOR:    compute_res = operand_a ^ operand_b;  // XOR
                    ALU_OR:     compute_res = operand_a | operand_b;  // OR
                    ALU_AND:    compute_res = operand_a & operand_b;  // AND
                    ALU_SLL:    compute_res = operand_a << operand_b[5:0];  // SLL
                    ALU_SRL:    compute_res = operand_a >> operand_b[5:0];  // SRL
                    ALU_SRA:    compute_res = $signed(operand_a) >>> operand_b[5:0];  // SRA
                    ALU_SLT:    compute_res = ($signed(operand_a) < $signed(operand_b)) ? 64'h1 : 64'h0;  // SLT
                    ALU_SLTU:   compute_res = (operand_a < operand_b) ? 64'h1 : 64'h0;  // SLTU
                    ALU_AUIPC:  compute_res = operand_a + operand_b;  // AUIPC
                    ALU_LUI:    compute_res = operand_b;  // LUI
                    ALU_MUL:    compute_res = operand_a * operand_b;
                    ALU_MULH:   compute_res = mulh_ss(operand_a, operand_b);
                    ALU_MULHSU: compute_res = mulh_su(operand_a, operand_b);
                    ALU_MULHU:  compute_res = mulh_uu(operand_a, operand_b);
                    ALU_DIV:    compute_res = 64'h0;
                    ALU_DIVU:   compute_res = 64'h0;
                    ALU_REM:    compute_res = 64'h0;
                    ALU_REMU:   compute_res = 64'h0;
                    ALU_MULW:   compute_res = signext32(mulw_32(operand_a[31:0], operand_b[31:0]));
                    ALU_DIVW:   compute_res = 64'h0;
                    ALU_DIVUW:  compute_res = 64'h0;
                    ALU_REMW:   compute_res = 64'h0;
                    ALU_REMUW:  compute_res = 64'h0;
                    default:    compute_res = 64'h0;
                endcase
            end
        end
    endfunction

    function automatic logic [31:0] compute_res_w(
        input logic [63:0] operand_a,
        input logic [63:0] operand_b,
        input logic [4:0]  alu_op,
        input logic [63:0] full_res
    );
        begin
            case (alu_op)
                ALU_SLL: compute_res_w = operand_a[31:0] << operand_b[4:0];               // SLLW/SLLIW
                ALU_SRL: compute_res_w = operand_a[31:0] >> operand_b[4:0];               // SRLW/SRLIW
                ALU_SRA: compute_res_w = $signed(operand_a[31:0]) >>> operand_b[4:0];     // SRAW/SRAIW
                default: compute_res_w = full_res[31:0];
            endcase
        end
    endfunction

    always_comb begin
        res0 = compute_res(operand_a0, operand_b0, alu_op0, branch_0);
        res0_w = compute_res_w(operand_a0, operand_b0, alu_op0, res0);
        result0 = is_32bit_0 ? {{32{res0_w[31]}}, res0_w} : res0;
    end

    always_comb begin
        res1 = compute_res(operand_a1, operand_b1, alu_op1, branch_1);
        res1_w = compute_res_w(operand_a1, operand_b1, alu_op1, res1);
        result1 = is_32bit_1 ? {{32{res1_w[31]}}, res1_w} : res1;
    end

endmodule
