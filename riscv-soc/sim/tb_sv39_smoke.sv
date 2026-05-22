module tb_sv39_smoke;
    localparam int MEM_SIZE = 65536;
    localparam logic [63:0] RESULT_ADDR  = 64'h0000_0000_0000_2000;
    localparam logic [63:0] STATUS_ADDR  = 64'h0000_0000_0000_2008;
    localparam logic [63:0] DATA_ADDR    = 64'h0000_0000_0000_2010;
    localparam logic [63:0] STORE_ADDR   = 64'h0000_0000_0000_2018;
    localparam logic [63:0] TRAPCNT_ADDR = 64'h0000_0000_0000_2020;
    localparam logic [63:0] EXPECT_STORE = 64'ha5a5_a5a5_5a5a_5a5a;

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
        $readmemh("software/sv39_smoke.hex", mem);
        $display("Loaded sv39_smoke.hex");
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
                if ((load64(STORE_ADDR) == EXPECT_STORE) && (load64(TRAPCNT_ADDR) == 64'd1)) begin
                    $display("PASS: SV39 smoke passed, store=0x%016h trap_count=%0d", load64(STORE_ADDR), load64(TRAPCNT_ADDR));
                end else begin
                    $display("FAIL: SV39 smoke status mismatch, store=0x%016h trap_count=%0d", load64(STORE_ADDR), load64(TRAPCNT_ADDR));
                end
                $finish;
            end

            if (load64(RESULT_ADDR) == 64'h0000_0000_0000_dead) begin
                $display("FAIL: SV39 smoke wrote failure code, status=%0d data=0x%016h store=0x%016h trap_count=%0d pc=0x%016h", load64(STATUS_ADDR), load64(DATA_ADDR), load64(STORE_ADDR), load64(TRAPCNT_ADDR), cpu.pc);
                $display("  csr mcause=0x%016h mepc=0x%016h mtval=0x%016h mtvec=0x%016h", cpu.u_csr.mcause, cpu.u_csr.mepc, cpu.u_csr.mtval, cpu.u_csr.mtvec);
                $display("  mmu itlb_hit=%b dtlb_hit=%b ptw_busy=%b owner_if=%b ptw_addr=0x%016h", cpu.itlb_hit, cpu.dtlb_hit, cpu.ptw_busy, cpu.ptw_owner_if, cpu.ptw_mem_araddr);
                $display("  ptw_done=%b ptw_fault=%b ptw_ppn=0x%011h ptw_flags=0x%02h dtlb_flags=0x%02h", cpu.ptw_done, cpu.ptw_fault, cpu.ptw_ppn, cpu.ptw_flags, cpu.dtlb_flags);
                $finish;
            end

            if (cycle > 3000) begin
                $display("FAIL: SV39 smoke timeout, pc=0x%016h satp=0x%016h trap_count=%0d result=0x%016h", cpu.pc, cpu.csr_satp, load64(TRAPCNT_ADDR), load64(RESULT_ADDR));
                $display("  if_vm=%b d_vm=%b itlb_hit=%b dtlb_hit=%b stall_if=%b stall_d=%b ptw_busy=%b ptw_start=%b owner_if=%b", cpu.if_vm_enable, cpu.d_vm_enable, cpu.itlb_hit, cpu.dtlb_hit, cpu.stall_for_immu, cpu.stall_for_dmmu, cpu.ptw_busy, cpu.ptw_start, cpu.ptw_owner_if);
                $display("  ex_mem_valid=%b mem_rd=%b mem_wr=%b ex_mem_addr=0x%016h dmem_phys=0x%016h", cpu.ex_mem_valid_0, cpu.ex_mem_mem_read_0, cpu.ex_mem_mem_write_0, cpu.ex_mem_alu_result_0, cpu.dmem_phys_addr);
                $display("  ptw_addr=0x%016h dmem_araddr=0x%016h dmem_arvalid=%b dmem_rvalid=%b", cpu.ptw_mem_araddr, dmem_araddr, dmem_arvalid, dmem_rvalid);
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
