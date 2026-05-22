`timescale 10ns / 1ns

module simple_cpu_test
();

    reg       cpu_clk;
    reg       cpu_rst;
    
    initial begin
	    cpu_clk = 1'b0;
	    cpu_rst = 1'b1;
	    # 3
	    cpu_rst = 1'b0;
	    
	    # 2000000
	    $finish;
    end
    
    always begin
	    # 1 cpu_clk = ~cpu_clk;
    end

    simple_cpu_top    u_simple_cpu (
	//AXI AR Channel
        .simple_cpu_axi_if_araddr    ('d0),
	.simple_cpu_axi_if_arvalid   ('d0),

	//AXI AW Channel
        .simple_cpu_axi_if_awaddr    ('d0),
        .simple_cpu_axi_if_awvalid   ('d0),

	//AXI B Channel
	.simple_cpu_axi_if_bready    ('d0),

	//AXI R Channel
	.simple_cpu_axi_if_rready    ('d0),

	//AXI W Channel
        .simple_cpu_axi_if_wdata     ('d0),
        .simple_cpu_axi_if_wstrb     ('d0),
        .simple_cpu_axi_if_wvalid    ('d0),

        .clk        (cpu_clk),
	.resetn     (~cpu_rst),
        .cpu_rst    (cpu_rst)
    );

    `define RST       u_simple_cpu.u_simple_cpu.rst
    
    `define RF_WEN    u_simple_cpu.u_simple_cpu.RF_wen
    `define RF_WADDR  u_simple_cpu.u_simple_cpu.RF_waddr
    `define RF_WDATA  u_simple_cpu.u_simple_cpu.RF_wdata
    
    `define MEM_WEN   u_simple_cpu.u_simple_cpu.MemWrite
    `define MEM_ADDR  u_simple_cpu.u_simple_cpu.Address
    `define MEM_WSTRB u_simple_cpu.u_simple_cpu.Write_strb
    `define MEM_WDATA u_simple_cpu.u_simple_cpu.Write_data
    `define MEM_READ  u_simple_cpu.u_simple_cpu.MemRead
    `define PC        u_simple_cpu.u_simple_cpu.PC
    
    // _ref: format of CPU execution trace
    // bit_cmp: specify whether the bit needs to be compared
    /*
     * type:
     * 1: Write RF    1 PC(32'h) addr(5'd) data(32'h) bit_cmp(32'h) mem_read(1'b)
     * 2: Write Mem   2 PC(32'h) addr(32'h) strb(4'h) data(32'h) bit_cmp(32'h)
     * 3: Branch      3 PC(32'h) new_PC(32'h)
     * 4: jump & link 4 PC(32'h) new_PC(32'h) addr(5'd) data(32'h)
     */
    reg [31:0] PC_ref, new_PC_ref;
    reg [ 4:0] rf_waddr_ref;
    reg [31:0] rf_wdata_ref, rf_bit_cmp_ref;
    reg [31:0] mem_addr_ref, mem_wdata_ref, mem_bit_cmp_ref;
    reg [ 3:0] mem_wstrb_ref;
    reg        mem_read_ref;

    integer trace_file, type_num;
    integer ret;
    
    initial
    begin
	    trace_file = $fopen(`TRACE_FILE, "r");
	    if(trace_file == 0)
	    begin
		    $display("ERROR: open file failed.");
		    $finish;
	    end
    end
    
    always @(posedge cpu_clk)
    begin
			if ((`MEM_WEN == 1'b1) & (`MEM_ADDR == 32'h0C) & (`MEM_WDATA == 32'h0))
			begin
				$display("=================================================");
				$display("Benchmark simulation passed!!!");
				$display("=================================================");
				$finish;
			end
		end
    
    reg [4095:0] dumpfile;
    initial begin
	    if ($value$plusargs("DUMP=%s", dumpfile))
	    begin
		    $dumpfile(dumpfile);
		    $dumpvars();
	    end
    end

endmodule

