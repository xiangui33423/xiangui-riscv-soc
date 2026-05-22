module tb_csr_trap_smoke;
    localparam int MEM_SIZE = 65536;
    localparam logic [63:0] RESULT_ADDR = 64'h0000_0000_0000_2000;
    localparam logic [63:0] TRAPCNT_ADDR = 64'h0000_0000_0000_2008;

    logic clk = 0, rst_n;
    always #5 clk = ~clk;

    logic [63:0]  imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic         imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic         dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic         dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;

    logic [7:0] mem [0:MEM_SIZE-1];
    integer i;
    integer cycle = 0;

    rv64_superscalar_6stage cpu(.*);

    function automatic [63:0] load64(input [63:0] addr);
        begin
            load64 = {
                mem[addr[15:0] + 16'd7], mem[addr[15:0] + 16'd6],
                mem[addr[15:0] + 16'd5], mem[addr[15:0] + 16'd4],
                mem[addr[15:0] + 16'd3], mem[addr[15:0] + 16'd2],
                mem[addr[15:0] + 16'd1], mem[addr[15:0] + 16'd0]
            };
        end
    endfunction

    task automatic write_mem_byte(input [63:0] addr, input [7:0] data);
        begin
            if (addr < MEM_SIZE) mem[addr[15:0]] <= data;
        end
    endtask

    task automatic handle_store(
        input [63:0] addr,
        input [63:0] data,
        input [2:0]  funct3
    );
        begin
            case (funct3)
                3'b000: write_mem_byte(addr, data[7:0]);
                3'b001: begin
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                end
                3'b010: begin
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                    write_mem_byte(addr + 64'd2, data[23:16]);
                    write_mem_byte(addr + 64'd3, data[31:24]);
                end
                default: begin
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                    write_mem_byte(addr + 64'd2, data[23:16]);
                    write_mem_byte(addr + 64'd3, data[31:24]);
                    write_mem_byte(addr + 64'd4, data[39:32]);
                    write_mem_byte(addr + 64'd5, data[47:40]);
                    write_mem_byte(addr + 64'd6, data[55:48]);
                    write_mem_byte(addr + 64'd7, data[63:56]);
                end
            endcase
        end
    endtask

    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) mem[i] = 8'h00;
        $readmemh("software/csr_trap_smoke.hex", mem);
        $display("Loaded csr_trap_smoke.hex");
    end

    assign imem_arready = 1'b1;
    assign imem_rvalid  = imem_arvalid;
    assign imem_rdata = {mem[imem_araddr[15:0]+15], mem[imem_araddr[15:0]+14],
                         mem[imem_araddr[15:0]+13], mem[imem_araddr[15:0]+12],
                         mem[imem_araddr[15:0]+11], mem[imem_araddr[15:0]+10],
                         mem[imem_araddr[15:0]+9],  mem[imem_araddr[15:0]+8],
                         mem[imem_araddr[15:0]+7],  mem[imem_araddr[15:0]+6],
                         mem[imem_araddr[15:0]+5],  mem[imem_araddr[15:0]+4],
                         mem[imem_araddr[15:0]+3],  mem[imem_araddr[15:0]+2],
                         mem[imem_araddr[15:0]+1],  mem[imem_araddr[15:0]]};

    assign dmem_arready = 1'b1;
    assign dmem_rvalid  = dmem_arvalid;
    assign dmem_rdata = {mem[dmem_araddr[15:0]+15], mem[dmem_araddr[15:0]+14],
                         mem[dmem_araddr[15:0]+13], mem[dmem_araddr[15:0]+12],
                         mem[dmem_araddr[15:0]+11], mem[dmem_araddr[15:0]+10],
                         mem[dmem_araddr[15:0]+9],  mem[dmem_araddr[15:0]+8],
                         mem[dmem_araddr[15:0]+7],  mem[dmem_araddr[15:0]+6],
                         mem[dmem_araddr[15:0]+5],  mem[dmem_araddr[15:0]+4],
                         mem[dmem_araddr[15:0]+3],  mem[dmem_araddr[15:0]+2],
                         mem[dmem_araddr[15:0]+1],  mem[dmem_araddr[15:0]]};
    assign dmem_awready = 1'b1;
    assign dmem_wready  = 1'b1;
    assign dmem_bvalid  = dmem_awvalid && dmem_wvalid;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;

            if (dmem_awvalid && dmem_wvalid)
                handle_store(cpu.u_lsu.addr_reg, cpu.u_lsu.wdata_reg, cpu.u_lsu.funct3_reg);

            if (load64(RESULT_ADDR) == 64'd1) begin
                $display("PASS: CSR/trap smoke test passed, trap_count=%0d", load64(TRAPCNT_ADDR));
                $finish;
            end

            if (load64(RESULT_ADDR) == 64'h0000_0000_0000_dead) begin
                $display("FAIL: CSR/trap smoke test wrote failure code, trap_count=%0d", load64(TRAPCNT_ADDR));
                $finish;
            end

            if (cycle > 500) begin
                $display("FAIL: CSR/trap smoke test timeout, pc=0x%016h trap_count=%0d result=0x%016h",
                         cpu.pc, load64(TRAPCNT_ADDR), load64(RESULT_ADDR));
                $finish;
            end
        end
    end

    initial begin
        rst_n = 1'b0;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;
    end
endmodule
