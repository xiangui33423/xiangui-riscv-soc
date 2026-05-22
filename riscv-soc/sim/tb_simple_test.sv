// Simple testbench with hardcoded instructions
module tb_simple_test;
    logic clk, rst_n;
    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;

    rv64_superscalar_6stage cpu (.*);

    // Clock
    initial clk = 0;
    always #5 clk = ~clk;

    // Memory array
    logic [7:0] mem [0:1023];

    initial begin
        // Program: x1=5, x2=10, x3=x1+x2
        mem[0] = 8'h93; mem[1] = 8'h00; mem[2] = 8'h50; mem[3] = 8'h00; // addi x1,x0,5
        mem[4] = 8'h13; mem[5] = 8'h01; mem[6] = 8'ha0; mem[7] = 8'h00; // addi x2,x0,10
        mem[8] = 8'hb3; mem[9] = 8'h81; mem[10] = 8'h20; mem[11] = 8'h00; // add x3,x1,x2
        mem[12] = 8'h13; mem[13] = 8'h00; mem[14] = 8'h00; mem[15] = 8'h00; // nop
    end

    // Instruction memory
    always_ff @(posedge clk) begin
        if (imem_arvalid && imem_arready) begin
            imem_rdata <= {mem[imem_araddr+15], mem[imem_araddr+14], mem[imem_araddr+13], mem[imem_araddr+12],
                           mem[imem_araddr+11], mem[imem_araddr+10], mem[imem_araddr+9],  mem[imem_araddr+8],
                           mem[imem_araddr+7],  mem[imem_araddr+6],  mem[imem_araddr+5],  mem[imem_araddr+4],
                           mem[imem_araddr+3],  mem[imem_araddr+2],  mem[imem_araddr+1],  mem[imem_araddr]};
            imem_rvalid <= 1'b1;
        end else if (imem_rready) imem_rvalid <= 1'b0;
    end
    assign imem_arready = 1'b1;

    // Data memory (simple)
    assign dmem_arready = 1'b1;
    assign dmem_awready = 1'b1;
    assign dmem_wready = 1'b1;
    assign dmem_bvalid = 1'b0;
    assign dmem_rdata = 128'h0;
    assign dmem_rvalid = dmem_arvalid;

    initial begin
        rst_n = 0;
        imem_rvalid = 0;
        imem_rdata = 128'h0;
        #20 rst_n = 1;
        #200;
        $display("x1=%0d x2=%0d x3=%0d", cpu.u_regfile.regs[1], cpu.u_regfile.regs[2], cpu.u_regfile.regs[3]);
        $finish;
    end
endmodule
