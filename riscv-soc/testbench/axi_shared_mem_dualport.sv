module axi_shared_mem_dualport #(
    parameter int MEM_BYTES = 2 * 1024 * 1024,
    parameter string PROGRAM_HEX = "",
    parameter string PROGRAM_BIN = ""
) (
    input  logic         clk,
    input  logic         rst_n,

    input  logic [63:0]  a_axi_araddr,
    input  logic [2:0]   a_axi_arprot,
    input  logic         a_axi_arvalid,
    output logic         a_axi_arready,
    output logic [127:0] a_axi_rdata,
    output logic [1:0]   a_axi_rresp,
    output logic         a_axi_rvalid,
    input  logic         a_axi_rready,
    input  logic [63:0]  a_axi_awaddr,
    input  logic [2:0]   a_axi_awprot,
    input  logic         a_axi_awvalid,
    output logic         a_axi_awready,
    input  logic [127:0] a_axi_wdata,
    input  logic [15:0]  a_axi_wstrb,
    input  logic         a_axi_wvalid,
    output logic         a_axi_wready,
    output logic [1:0]   a_axi_bresp,
    output logic         a_axi_bvalid,
    input  logic         a_axi_bready,

    input  logic [63:0]  b_axi_araddr,
    input  logic [2:0]   b_axi_arprot,
    input  logic         b_axi_arvalid,
    output logic         b_axi_arready,
    output logic [127:0] b_axi_rdata,
    output logic [1:0]   b_axi_rresp,
    output logic         b_axi_rvalid,
    input  logic         b_axi_rready,
    input  logic [63:0]  b_axi_awaddr,
    input  logic [2:0]   b_axi_awprot,
    input  logic         b_axi_awvalid,
    output logic         b_axi_awready,
    input  logic [127:0] b_axi_wdata,
    input  logic [15:0]  b_axi_wstrb,
    input  logic         b_axi_wvalid,
    output logic         b_axi_wready,
    output logic [1:0]   b_axi_bresp,
    output logic         b_axi_bvalid,
    input  logic         b_axi_bready
);

    logic [7:0] mem [0:MEM_BYTES-1];

    logic        a_rd_pending, b_rd_pending;
    logic [63:0] a_rd_addr_reg, b_rd_addr_reg;
    logic [127:0] a_rdata_reg, b_rdata_reg;
    logic        a_wr_addr_valid, b_wr_addr_valid;
    logic [63:0] a_wr_addr_reg, b_wr_addr_reg;
    integer i;

    function automatic [127:0] build_read_data(input logic [63:0] addr);
        logic [127:0] data_q;
        logic [63:0]  base;
        integer       b;
        begin
            data_q = '0;
            base = {addr[63:4], 4'b0000};
            for (b = 0; b < 16; b = b + 1)
                if ((base + b) < MEM_BYTES)
                    data_q[b*8 +: 8] = mem[base + b];
            build_read_data = data_q;
        end
    endfunction

    task automatic commit_write(
        input logic [63:0]  addr,
        input logic [127:0] data,
        input logic [15:0]  strb
    );
        logic [63:0] base;
        integer      b;
        begin
            base = {addr[63:4], 4'b0000};
            for (b = 0; b < 16; b = b + 1)
                if (strb[b] && ((base + b) < MEM_BYTES))
                    mem[base + b] = data[b*8 +: 8];
        end
    endtask

    assign a_axi_arready = !a_rd_pending && !a_axi_rvalid;
    assign a_axi_awready = !a_wr_addr_valid && !a_axi_bvalid;
    assign a_axi_wready  = a_wr_addr_valid && !a_axi_bvalid;
    assign a_axi_rresp   = 2'b00;
    assign a_axi_bresp   = 2'b00;
    assign a_axi_rdata   = a_rdata_reg;

    assign b_axi_arready = !b_rd_pending && !b_axi_rvalid;
    assign b_axi_awready = !b_wr_addr_valid && !b_axi_bvalid;
    assign b_axi_wready  = b_wr_addr_valid && !b_axi_bvalid;
    assign b_axi_rresp   = 2'b00;
    assign b_axi_bresp   = 2'b00;
    assign b_axi_rdata   = b_rdata_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_rd_pending   <= 1'b0;
            a_rd_addr_reg  <= '0;
            a_rdata_reg    <= '0;
            a_axi_rvalid   <= 1'b0;
            a_wr_addr_valid<= 1'b0;
            a_wr_addr_reg  <= '0;
            a_axi_bvalid   <= 1'b0;

            b_rd_pending   <= 1'b0;
            b_rd_addr_reg  <= '0;
            b_rdata_reg    <= '0;
            b_axi_rvalid   <= 1'b0;
            b_wr_addr_valid<= 1'b0;
            b_wr_addr_reg  <= '0;
            b_axi_bvalid   <= 1'b0;
        end else begin
            if (!a_rd_pending && !a_axi_rvalid && a_axi_arvalid) begin
                a_rd_pending  <= 1'b1;
                a_rd_addr_reg <= a_axi_araddr;
            end else if (a_rd_pending) begin
                a_rdata_reg  <= build_read_data(a_rd_addr_reg);
                a_axi_rvalid <= 1'b1;
                a_rd_pending <= 1'b0;
            end else if (a_axi_rvalid && a_axi_rready) begin
                a_axi_rvalid <= 1'b0;
            end

            if (!b_rd_pending && !b_axi_rvalid && b_axi_arvalid) begin
                b_rd_pending  <= 1'b1;
                b_rd_addr_reg <= b_axi_araddr;
            end else if (b_rd_pending) begin
                b_rdata_reg  <= build_read_data(b_rd_addr_reg);
                b_axi_rvalid <= 1'b1;
                b_rd_pending <= 1'b0;
            end else if (b_axi_rvalid && b_axi_rready) begin
                b_axi_rvalid <= 1'b0;
            end

            if (!a_wr_addr_valid && !a_axi_bvalid && a_axi_awvalid) begin
                a_wr_addr_valid <= 1'b1;
                a_wr_addr_reg   <= a_axi_awaddr;
            end else if (a_wr_addr_valid && !a_axi_bvalid && a_axi_wvalid) begin
                commit_write(a_wr_addr_reg, a_axi_wdata, a_axi_wstrb);
                a_wr_addr_valid <= 1'b0;
                a_axi_bvalid    <= 1'b1;
            end else if (a_axi_bvalid && a_axi_bready) begin
                a_axi_bvalid    <= 1'b0;
            end

            if (!b_wr_addr_valid && !b_axi_bvalid && b_axi_awvalid) begin
                b_wr_addr_valid <= 1'b1;
                b_wr_addr_reg   <= b_axi_awaddr;
            end else if (b_wr_addr_valid && !b_axi_bvalid && b_axi_wvalid) begin
                commit_write(b_wr_addr_reg, b_axi_wdata, b_axi_wstrb);
                b_wr_addr_valid <= 1'b0;
                b_axi_bvalid    <= 1'b1;
            end else if (b_axi_bvalid && b_axi_bready) begin
                b_axi_bvalid    <= 1'b0;
            end
        end
    end

    integer fd;
    integer bytes_read;

    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1)
            mem[i] = 8'h00;
        if (PROGRAM_BIN != "") begin
            fd = $fopen(PROGRAM_BIN, "rb");
            if (fd == 0) begin
                $display("ERROR: failed to open binary image: %s", PROGRAM_BIN);
                $finish;
            end
            bytes_read = $fread(mem, fd);
            $fclose(fd);
            $display("[axi_shared_mem_dualport] loaded %0d bytes from %s", bytes_read, PROGRAM_BIN);
        end else if (PROGRAM_HEX != "") begin
            $readmemh(PROGRAM_HEX, mem);
            $display("[axi_shared_mem_dualport] loaded hex image %s", PROGRAM_HEX);
        end
    end

endmodule
