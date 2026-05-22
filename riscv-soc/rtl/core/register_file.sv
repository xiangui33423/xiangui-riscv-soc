// ============================================================================
// Register File
// ============================================================================
// Description: 32 general-purpose registers with 2 read ports and 1 write port
//              x0 is hardwired to zero
//              Includes internal forwarding from EX/MEM and MEM/WB stages
// ============================================================================

module register_file (
    input  logic        clk,
    input  logic        rst_n,

    // Read port 1
    input  logic [4:0]  rs1_addr,
    output logic [31:0] rs1_data,

    // Read port 2
    input  logic [4:0]  rs2_addr,
    output logic [31:0] rs2_data,

    // Write port (from WB stage)
    input  logic [4:0]  rd_addr,
    input  logic [31:0] rd_data,
    input  logic        reg_write,

    // Forwarding from ID/EX stage (EX stage result)
    input  logic [4:0]  id_ex_rd_addr,
    input  logic [31:0] id_ex_rd_data,
    input  logic        id_ex_reg_write,

    // Forwarding from EX/MEM stage
    input  logic [4:0]  ex_mem_rd_addr,
    input  logic [31:0] ex_mem_rd_data,
    input  logic        ex_mem_reg_write
);

    // Register array (x1 to x31, x0 is not stored)
    logic [31:0] regs [1:31];

    // Write operation (synchronous)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 1; i < 32; i++) begin
                regs[i] <= 32'h0;
            end
        end else if (reg_write && rd_addr != 5'h0) begin
            regs[rd_addr] <= rd_data;

        end
    end

    // Read operation (combinational with multi-stage forwarding)
    // Priority: ID/EX stage (EX result) > WB stage (current write) > EX/MEM stage > Register array
    assign rs1_data = (rs1_addr == 5'h0) ? 32'h0 :
                      (id_ex_reg_write && rs1_addr == id_ex_rd_addr && id_ex_rd_addr != 5'h0) ? id_ex_rd_data :
                      (reg_write && rs1_addr == rd_addr) ? rd_data :
                      (ex_mem_reg_write && rs1_addr == ex_mem_rd_addr && ex_mem_rd_addr != 5'h0) ? ex_mem_rd_data :
                      regs[rs1_addr];

    assign rs2_data = (rs2_addr == 5'h0) ? 32'h0 :
                      (id_ex_reg_write && rs2_addr == id_ex_rd_addr && id_ex_rd_addr != 5'h0) ? id_ex_rd_data :
                      (reg_write && rs2_addr == rd_addr) ? rd_data :
                      (ex_mem_reg_write && rs2_addr == ex_mem_rd_addr && ex_mem_rd_addr != 5'h0) ? ex_mem_rd_data :
                      regs[rs2_addr];

endmodule
