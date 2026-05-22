// ============================================================================
// MEM/WB Pipeline Registers
// ============================================================================
// Description: Pipeline registers between Memory and Write-Back stages
// ============================================================================

module mem_wb_regs (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        stall_mem,

    // Inputs from MEM stage
    input  logic [31:0] ex_mem_alu_result,
    input  logic [31:0] mem_data_mem,
    input  logic [31:0] id_ex_pc_plus_4,
    input  logic [4:0]  ex_mem_rd_addr,
    input  logic        ex_mem_reg_write,
    input  logic [1:0]  ex_mem_reg_src,
    input  logic        ex_mem_valid,

    // Outputs to WB stage
    output logic [31:0] mem_wb_alu_result,
    output logic [31:0] mem_wb_mem_data,
    output logic [31:0] mem_wb_pc_plus_4,
    output logic [4:0]  mem_wb_rd_addr,
    output logic        mem_wb_reg_write,
    output logic [1:0]  mem_wb_reg_src,
    output logic        mem_wb_valid
);

    // ========================================================================
    // Pipeline registers
    // ========================================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_wb_alu_result <= 32'h0;
            mem_wb_mem_data <= 32'h0;
            mem_wb_pc_plus_4 <= 32'h4;
            mem_wb_rd_addr <= 5'h0;
            mem_wb_reg_write <= 1'b0;
            mem_wb_reg_src <= 2'b00;
            mem_wb_valid <= 1'b0;
        end else if (!stall_mem) begin
            mem_wb_alu_result <= ex_mem_alu_result;
            mem_wb_mem_data <= mem_data_mem;
            mem_wb_pc_plus_4 <= id_ex_pc_plus_4;
            mem_wb_rd_addr <= ex_mem_rd_addr;
            mem_wb_reg_write <= ex_mem_reg_write;
            mem_wb_reg_src <= ex_mem_reg_src;
            mem_wb_valid <= ex_mem_valid;

        end else begin
            // Hold current values when stalled.
        end
    end

endmodule
