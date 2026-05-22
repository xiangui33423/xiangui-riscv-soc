module tb_hello;
    localparam int MEM_SIZE = 65536;
    localparam int EXPECTED_LEN = 12;

    logic clk = 0, rst_n;
    always #5 clk = ~clk;

    logic [63:0] imem_araddr, dmem_araddr, dmem_awaddr;
    logic [127:0] imem_rdata, dmem_rdata, dmem_wdata;
    logic imem_arvalid, imem_arready, imem_rvalid, imem_rready;
    logic dmem_arvalid, dmem_arready, dmem_rvalid, dmem_rready;
    logic dmem_awvalid, dmem_awready, dmem_wvalid, dmem_wready, dmem_bvalid, dmem_bready;

    rv64_superscalar_6stage cpu(.*);

    logic [7:0] mem [0:MEM_SIZE-1];
    logic [7:0] expected [0:EXPECTED_LEN-1];
    integer i;
    integer cycle = 0;
    integer uart_idx = 0;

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
                3'b000: write_mem_byte(addr, data[7:0]);        // SB
                3'b001: begin                                   // SH
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                end
                3'b010: begin                                   // SW
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                    write_mem_byte(addr + 64'd2, data[23:16]);
                    write_mem_byte(addr + 64'd3, data[31:24]);
                end
                3'b011: begin                                   // SD
                    write_mem_byte(addr + 64'd0, data[7:0]);
                    write_mem_byte(addr + 64'd1, data[15:8]);
                    write_mem_byte(addr + 64'd2, data[23:16]);
                    write_mem_byte(addr + 64'd3, data[31:24]);
                    write_mem_byte(addr + 64'd4, data[39:32]);
                    write_mem_byte(addr + 64'd5, data[47:40]);
                    write_mem_byte(addr + 64'd6, data[55:48]);
                    write_mem_byte(addr + 64'd7, data[63:56]);
                end
                default: write_mem_byte(addr, data[7:0]);
            endcase
        end
    endtask

    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) mem[i] = 8'h00;

        expected[0]  = "H";
        expected[1]  = "e";
        expected[2]  = "l";
        expected[3]  = "l";
        expected[4]  = "o";
        expected[5]  = " ";
        expected[6]  = "W";
        expected[7]  = "o";
        expected[8]  = "r";
        expected[9]  = "l";
        expected[10] = "d";
        expected[11] = "\n";

        $readmemh("software/hello.hex", mem);
        $display("Loaded hello.hex");
    end

    assign imem_arready = 1'b1;
    assign imem_rvalid = imem_arvalid;
    assign imem_rdata = {mem[imem_araddr[15:0]+15], mem[imem_araddr[15:0]+14],
                         mem[imem_araddr[15:0]+13], mem[imem_araddr[15:0]+12],
                         mem[imem_araddr[15:0]+11], mem[imem_araddr[15:0]+10],
                         mem[imem_araddr[15:0]+9],  mem[imem_araddr[15:0]+8],
                         mem[imem_araddr[15:0]+7],  mem[imem_araddr[15:0]+6],
                         mem[imem_araddr[15:0]+5],  mem[imem_araddr[15:0]+4],
                         mem[imem_araddr[15:0]+3],  mem[imem_araddr[15:0]+2],
                         mem[imem_araddr[15:0]+1],  mem[imem_araddr[15:0]]};

    assign dmem_arready = 1'b1;
    assign dmem_rvalid = dmem_arvalid;
    assign dmem_rdata = {mem[dmem_araddr[15:0]+15], mem[dmem_araddr[15:0]+14],
                         mem[dmem_araddr[15:0]+13], mem[dmem_araddr[15:0]+12],
                         mem[dmem_araddr[15:0]+11], mem[dmem_araddr[15:0]+10],
                         mem[dmem_araddr[15:0]+9],  mem[dmem_araddr[15:0]+8],
                         mem[dmem_araddr[15:0]+7],  mem[dmem_araddr[15:0]+6],
                         mem[dmem_araddr[15:0]+5],  mem[dmem_araddr[15:0]+4],
                         mem[dmem_araddr[15:0]+3],  mem[dmem_araddr[15:0]+2],
                         mem[dmem_araddr[15:0]+1],  mem[dmem_araddr[15:0]]};
    assign dmem_awready = 1'b1;
    assign dmem_wready = 1'b1;
    assign dmem_bvalid = dmem_awvalid && dmem_wvalid;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;

            if (dmem_awvalid && dmem_wvalid) begin
                if (cpu.u_lsu.addr_reg == 64'h6000_0000) begin
                    $write("%c", cpu.u_lsu.wdata_reg[7:0]);

                    if (uart_idx >= EXPECTED_LEN) begin
                        $display("\nUnexpected extra UART byte: %02x", cpu.u_lsu.wdata_reg[7:0]);
                        $finish;
                    end

                    if (cpu.u_lsu.wdata_reg[7:0] !== expected[uart_idx]) begin
                        $display(
                            "\nUART mismatch at index %0d: got %02x expected %02x",
                            uart_idx, cpu.u_lsu.wdata_reg[7:0], expected[uart_idx]
                        );
                        $finish;
                    end

                    uart_idx <= uart_idx + 1;
                    if (uart_idx + 1 == EXPECTED_LEN) begin
                        $display("\nPASS: Hello World printed correctly");
                        $finish;
                    end
                end else begin
                    handle_store(cpu.u_lsu.addr_reg, cpu.u_lsu.wdata_reg, cpu.u_lsu.funct3_reg);
                end
            end

            if (cycle == 1000) begin
                $display("\nSimulation timeout at cycle 1000");
                $finish;
            end
        end
    end

    initial begin
        rst_n = 0;
        repeat(2) @(posedge clk);
        rst_n = 1;
    end
endmodule
