// ============================================================================
// RV64 Register File - 4 read, 2 write ports
// ============================================================================

module register_file_rv64 (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [4:0]  rs1_addr,
    output logic [63:0] rs1_data,
    input  logic [4:0]  rs2_addr,
    output logic [63:0] rs2_data,
    input  logic [4:0]  rs1_addr_1,
    output logic [63:0] rs1_data_1,
    input  logic [4:0]  rs2_addr_1,
    output logic [63:0] rs2_data_1,

    input  logic [4:0]  rd_addr,
    input  logic [63:0] rd_data,
    input  logic        reg_write,
    input  logic [4:0]  rd_addr_1,
    input  logic [63:0] rd_data_1,
    input  logic        reg_write_1
);

    logic [63:0] regs [1:31];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 1; i < 32; i++) regs[i] <= 64'h0;
        end else begin
            if (reg_write && reg_write_1 && rd_addr == rd_addr_1 && rd_addr != 5'h0) begin
                regs[rd_addr] <= rd_data_1;
            end else begin
                if (reg_write && rd_addr != 5'h0) regs[rd_addr] <= rd_data;
                if (reg_write_1 && rd_addr_1 != 5'h0 && rd_addr_1 != rd_addr) regs[rd_addr_1] <= rd_data_1;
            end
        end
    end

    assign rs1_data = (rs1_addr == 5'h0) ? 64'h0 : regs[rs1_addr];
    assign rs2_data = (rs2_addr == 5'h0) ? 64'h0 : regs[rs2_addr];
    assign rs1_data_1 = (rs1_addr_1 == 5'h0) ? 64'h0 : regs[rs1_addr_1];
    assign rs2_data_1 = (rs2_addr_1 == 5'h0) ? 64'h0 : regs[rs2_addr_1];

endmodule
