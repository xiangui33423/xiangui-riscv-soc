`timescale 10 ns / 1 ns

`define DATA_WIDTH 32

module alu(
    input  [`DATA_WIDTH - 1:0]  A,
    input  [`DATA_WIDTH - 1:0]  B,
    input  [2:0]                ALUop,
    output reg                  Overflow,
    output reg                  CarryOut,
    output reg                  Zero,
    output reg [`DATA_WIDTH-1:0] Result
);

    wire [`DATA_WIDTH-1:0] B_neg;      // 取反B用于SUB、SLT
    assign B_neg = ~B;

    reg [`DATA_WIDTH-1:0] sum;
    reg carry;

    always @(*) begin
        Overflow = 0;
        CarryOut = 0;
        Result = 0;
        Zero = 0;
        sum = 0;
        carry = 0;

        case (ALUop)
            3'b000: begin // AND
                Result = A & B;
                CarryOut = 0;
                Overflow = 0;
            end
            3'b001: begin // OR
                Result = A | B;
                CarryOut = 0;
                Overflow = 0;
            end
            3'b010: begin // ADD
                {CarryOut, sum} = {1'b0, A} + {1'b0, B};
                Result = sum;
                // 有符号溢出检测
                Overflow = (A[`DATA_WIDTH-1] == B[`DATA_WIDTH-1]) && (Result[`DATA_WIDTH-1] != A[`DATA_WIDTH-1]);
            end
            3'b110: begin // SUB = A + (~B + 1)
                {carry, sum} = {1'b0, A} + {1'b0, B_neg} + 1'b1;
                Result = sum;
                // 有符号溢出检测
                Overflow = (A[`DATA_WIDTH-1] != B[`DATA_WIDTH-1]) && (Result[`DATA_WIDTH-1] != A[`DATA_WIDTH-1]);
                CarryOut = ~carry;
            end
            3'b111: begin // SLT 有符号整数比较
                {carry, sum} = {1'b0, A} + {1'b0, B_neg} + 1'b1; // sum = A - B
                // 若溢出情况，判断符号位
                Overflow = (A[`DATA_WIDTH-1] != B[`DATA_WIDTH-1]) && (sum[`DATA_WIDTH-1] != A[`DATA_WIDTH-1]);
                Result = {{(`DATA_WIDTH-1){1'b0}}, (A[`DATA_WIDTH-1] != B[`DATA_WIDTH-1]) ?
                    A[`DATA_WIDTH-1] : sum[`DATA_WIDTH-1]}; // 结果加溢出位参与判断
                CarryOut = 0;
            end
            default: begin
                Result = 0;
                CarryOut = 0;
                Overflow = 0;
            end
        endcase

        // Zero flag
        Zero = (Result == 0);
    end

endmodule
