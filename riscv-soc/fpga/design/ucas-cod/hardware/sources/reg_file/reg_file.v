`timescale 10 ns / 1 ns

`define DATA_WIDTH 32
`define ADDR_WIDTH 5

module reg_file(
	input                       clk,
	input  [`ADDR_WIDTH - 1:0]  waddr,
	input  [`ADDR_WIDTH - 1:0]  raddr1,
	input  [`ADDR_WIDTH - 1:0]  raddr2,
	input                       wen,
	input  [`DATA_WIDTH - 1:0]  wdata,
	output [`DATA_WIDTH - 1:0]  rdata1,
	output [`DATA_WIDTH - 1:0]  rdata2
);

	reg [`DATA_WIDTH-1:0] regs [1:31];

	// 同步写，x0 不可写
	integer i;
	always @(posedge clk) begin
		if (wen && waddr != {`ADDR_WIDTH{1'b0}})
			regs[waddr] <= wdata;
	end

	// 异步读，x0 恒为 0
	assign rdata1 = (raddr1 == {`ADDR_WIDTH{1'b0}}) ? {`DATA_WIDTH{1'b0}} : regs[raddr1];
	assign rdata2 = (raddr2 == {`ADDR_WIDTH{1'b0}}) ? {`DATA_WIDTH{1'b0}} : regs[raddr2];

endmodule
