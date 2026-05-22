`timescale 10 ns / 1 ns

`define DATA_WIDTH 32

module shifter (
	input  [`DATA_WIDTH - 1:0] A,
	input  [              4:0] B,
	input  [              1:0] Shiftop,
	output [`DATA_WIDTH - 1:0] Result
);
	// Shiftop: 2'b00=SLL, 2'b10=SRL, 2'b11=SRA
	assign Result = (Shiftop == 2'b00) ? (A << B) :
	                (Shiftop == 2'b10) ? (A >> B) :
	                (Shiftop == 2'b11) ? ($signed(A) >>> B) :
	                {`DATA_WIDTH{1'b0}};

endmodule
