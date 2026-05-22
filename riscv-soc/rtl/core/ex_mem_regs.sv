// ============================================================================
// EX/MEM Pipeline Registers
// ============================================================================
// Description: Pipeline registers between Execute and Memory stages
// ============================================================================

module ex_mem_regs (
    input  logic        clk,
    input  logic        rst_n,

    // Stall signal
    input  logic        stall_mem,

    // Inputs from EX stage
    input  logic [31:0] alu_result_ex,
    input  logic [31:0] id_ex_pc_plus_4,  // 添加 PC+4 传递
    input  logic [31:0] rs2_forwarded_ex,  // Forwarded rs2 from EX stage
    input  logic [4:0]  id_ex_rd_addr,
    input  logic        id_ex_mem_read,
    input  logic        id_ex_mem_write,
    input  logic [2:0]  id_ex_mem_size,
    input  logic        id_ex_mem_unsigned,
    input  logic        id_ex_reg_write,
    input  logic [1:0]  id_ex_reg_src,
    input  logic        id_ex_valid,

    // Outputs to MEM stage
    output logic [31:0] ex_mem_alu_result,
    output logic [31:0] ex_mem_pc_plus_4,  // 添加 PC+4 输出
    output logic [31:0] ex_mem_rs2_data,
    output logic [4:0]  ex_mem_rd_addr,
    output logic        ex_mem_mem_read,
    output logic        ex_mem_mem_write,
    output logic [2:0]  ex_mem_mem_size,
    output logic        ex_mem_mem_unsigned,
    output logic        ex_mem_reg_write,
    output logic [1:0]  ex_mem_reg_src,
    output logic        ex_mem_valid
);

    // ========================================================================
    // Pipeline registers
    // ========================================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ex_mem_alu_result <= 32'h0;
            ex_mem_pc_plus_4 <= 32'h4;
            ex_mem_rs2_data <= 32'h0;
            ex_mem_rd_addr <= 5'h0;
            ex_mem_mem_read <= 1'b0;
            ex_mem_mem_write <= 1'b0;
            ex_mem_mem_size <= 3'h0;
            ex_mem_mem_unsigned <= 1'b0;
            ex_mem_reg_write <= 1'b0;
            ex_mem_reg_src <= 2'b00;
            ex_mem_valid <= 1'b0;
        end else if (!stall_mem) begin
            ex_mem_alu_result <= alu_result_ex;
            ex_mem_pc_plus_4 <= id_ex_pc_plus_4;
            ex_mem_rs2_data <= rs2_forwarded_ex;
            ex_mem_rd_addr <= id_ex_rd_addr;
            ex_mem_mem_read <= id_ex_mem_read;
            ex_mem_mem_write <= id_ex_mem_write;
            ex_mem_mem_size <= id_ex_mem_size;
            ex_mem_mem_unsigned <= id_ex_mem_unsigned;
            ex_mem_reg_write <= id_ex_reg_write;
            ex_mem_reg_src <= id_ex_reg_src;
            ex_mem_valid <= id_ex_valid;

        end
        // else: hold current values when stalled
    end

endmodule
