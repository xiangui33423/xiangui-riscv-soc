module tb_gpu_coherent;
    import noc_pkg::*;
    import gpu_pkg::*;

    localparam logic [31:0] GPU_BASE_ADDR = 32'h800e_0000;
    localparam logic [31:0] SRC_ADDR      = 32'h800e_0080;
    localparam logic [31:0] DST_ADDR      = 32'h800e_00c0;
    localparam logic [31:0] TEST_PATTERN  = 32'h2468_ace0;

    logic clk;
    logic rst_n;

    channel_fwd_t noc_tx;
    channel_bwd_t noc_tx_bwd;
    channel_fwd_t noc_rx;
    channel_bwd_t noc_rx_bwd;

    logic        direct_ctrl_en;
    gpu_cmd_e    direct_cmd;
    logic [31:0] direct_cmd_data;
    logic        direct_cmd_valid;
    logic [31:0] direct_status_data;
    logic        direct_gpu_busy;

    logic [63:0]  mem_araddr;
    logic         mem_arvalid;
    logic         mem_arready;
    logic [127:0] mem_rdata;
    logic         mem_rvalid;
    logic         mem_rready;
    logic [63:0]  mem_awaddr;
    logic         mem_awvalid;
    logic         mem_awready;
    logic [127:0] mem_wdata;
    logic [15:0]  mem_wstrb;
    logic         mem_wvalid;
    logic         mem_wready;
    logic         mem_bvalid;
    logic         mem_bready;
    logic         cache_inv_valid;
    logic [63:0]  cache_inv_addr;
    logic         cache_inv_ready;

    logic [7:0] mem_bytes [0:255];
    logic [63:0] rd_addr_q;
    logic        rd_pending_q;
    logic [63:0] wr_addr_q;
    logic        wr_addr_pending_q;
    integer read_count;
    integer write_count;
    integer inv_count;

    gpu_top #(
        .NODE_ID(8'h22)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .direct_ctrl_en(direct_ctrl_en),
        .direct_cmd(direct_cmd),
        .direct_cmd_data(direct_cmd_data),
        .direct_cmd_valid(direct_cmd_valid),
        .direct_status_data(direct_status_data),
        .direct_gpu_busy(direct_gpu_busy),
        .mem_araddr(mem_araddr),
        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_rdata(mem_rdata),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_awaddr(mem_awaddr),
        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_bvalid(mem_bvalid),
        .mem_bready(mem_bready),
        .cache_inv_valid(cache_inv_valid),
        .cache_inv_addr(cache_inv_addr),
        .cache_inv_ready(cache_inv_ready)
    );

    function automatic [31:0] gpu_inst_i(
        input [5:0] op,
        input [4:0] rd,
        input [4:0] rs1,
        input [15:0] imm16
    );
        begin
            gpu_inst_i = {op, rd, rs1, imm16};
        end
    endfunction

    function automatic [31:0] gpu_inst_store(
        input [5:0] op,
        input [4:0] rs1,
        input [4:0] rs2,
        input [10:0] imm11
    );
        begin
            gpu_inst_store = {op, 5'h0, rs1, rs2, imm11};
        end
    endfunction

    function automatic [127:0] load_line(input [63:0] addr);
        integer i;
        integer base;
        begin
            load_line = '0;
            base = int'(addr[7:0] & 8'hf0);
            for (i = 0; i < 16; i = i + 1)
                load_line[i*8 +: 8] = mem_bytes[base + i];
        end
    endfunction

    task automatic store_line(
        input [63:0] addr,
        input [127:0] line,
        input [15:0] strb
    );
        integer i;
        integer base;
        begin
            base = int'(addr[7:0] & 8'hf0);
            for (i = 0; i < 16; i = i + 1)
                if (strb[i])
                    mem_bytes[base + i] = line[i*8 +: 8];
        end
    endtask

    task automatic send_cmd(input gpu_cmd_e cmd, input [31:0] data);
        begin
            @(posedge clk);
            direct_cmd       <= cmd;
            direct_cmd_data  <= data;
            direct_cmd_valid <= 1'b1;
            @(posedge clk);
            direct_cmd_valid <= 1'b0;
            direct_cmd       <= CMD_NOP;
            direct_cmd_data  <= 32'h0;
        end
    endtask

    task automatic wait_gpu_idle;
        integer cycles;
        begin
            cycles = 0;
            while (direct_gpu_busy && (cycles < 200)) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            if (direct_gpu_busy) begin
                $display("ERROR: GPU did not become idle");
                $fatal(1);
            end
        end
    endtask

    function automatic [31:0] load_word(input [31:0] addr);
        integer base;
        begin
            base = int'(addr[7:0]);
            load_word = {mem_bytes[base + 3], mem_bytes[base + 2],
                         mem_bytes[base + 1], mem_bytes[base + 0]};
        end
    endfunction

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        integer i;
        rst_n = 1'b0;
        direct_ctrl_en = 1'b1;
        direct_cmd = CMD_NOP;
        direct_cmd_data = 32'h0;
        direct_cmd_valid = 1'b0;
        noc_tx_bwd = '1;
        noc_rx = '0;
        mem_arready = 1'b1;
        mem_awready = 1'b1;
        mem_wready = 1'b1;
        mem_rdata = '0;
        mem_rvalid = 1'b0;
        mem_bvalid = 1'b0;
        cache_inv_ready = 1'b1;
        rd_addr_q = '0;
        rd_pending_q = 1'b0;
        wr_addr_q = '0;
        wr_addr_pending_q = 1'b0;
        read_count = 0;
        write_count = 0;
        inv_count = 0;

        for (i = 0; i < 256; i = i + 1)
            mem_bytes[i] = 8'h00;

        mem_bytes[8'h80] = TEST_PATTERN[7:0];
        mem_bytes[8'h81] = TEST_PATTERN[15:8];
        mem_bytes[8'h82] = TEST_PATTERN[23:16];
        mem_bytes[8'h83] = TEST_PATTERN[31:24];

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        send_cmd(CMD_SET_ARGS, GPU_BASE_ADDR);
        send_cmd(CMD_WRITE_REG, 32'd1);
        send_cmd(CMD_LOAD_PROG, 32'd3);
        send_cmd(CMD_LOAD_PROG, gpu_inst_i(GPU_LOADGL, 5'd3, 5'd1, 16'h0080));
        send_cmd(CMD_LOAD_PROG, gpu_inst_store(GPU_STOREGL, 5'd1, 5'd3, 11'h0c0));
        send_cmd(CMD_LOAD_PROG, {GPU_HALT, 26'h0});
        send_cmd(CMD_LAUNCH, 32'h0);
        wait_gpu_idle();
        repeat (4) @(posedge clk);

        if (load_word(DST_ADDR) !== TEST_PATTERN) begin
            $display("ERROR: dst word mismatch got=%08x exp=%08x", load_word(DST_ADDR), TEST_PATTERN);
            $fatal(1);
        end
        if (read_count !== 1) begin
            $display("ERROR: unexpected read_count=%0d exp=1", read_count);
            $fatal(1);
        end
        if (write_count !== 1) begin
            $display("ERROR: unexpected write_count=%0d exp=1", write_count);
            $fatal(1);
        end
        if (inv_count !== 1) begin
            $display("ERROR: unexpected inv_count=%0d exp=1", inv_count);
            $fatal(1);
        end

        $display("PASS: gpu ISA coherent path copied %08x with read=%0d write=%0d inv=%0d",
                 load_word(DST_ADDR), read_count, write_count, inv_count);
        $finish;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_rvalid <= 1'b0;
            mem_bvalid <= 1'b0;
            rd_pending_q <= 1'b0;
            wr_addr_pending_q <= 1'b0;
            rd_addr_q <= '0;
            wr_addr_q <= '0;
            read_count <= 0;
            write_count <= 0;
            inv_count <= 0;
        end else begin
            mem_rvalid <= 1'b0;
            mem_bvalid <= 1'b0;

            if (mem_arvalid && mem_arready) begin
                rd_addr_q <= mem_araddr;
                rd_pending_q <= 1'b1;
            end
            if (rd_pending_q) begin
                mem_rdata <= load_line(rd_addr_q);
                mem_rvalid <= 1'b1;
                rd_pending_q <= 1'b0;
                read_count <= read_count + 1;
            end

            if (mem_awvalid && mem_awready) begin
                wr_addr_q <= mem_awaddr;
                wr_addr_pending_q <= 1'b1;
            end
            if (wr_addr_pending_q && mem_wvalid && mem_wready) begin
                store_line(wr_addr_q, mem_wdata, mem_wstrb);
                wr_addr_pending_q <= 1'b0;
                mem_bvalid <= 1'b1;
                write_count <= write_count + 1;
            end

            if (cache_inv_valid && cache_inv_ready)
                inv_count <= inv_count + 1;
        end
    end

endmodule
