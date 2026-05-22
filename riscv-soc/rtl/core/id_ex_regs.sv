// ============================================================================
// ID/EX Pipeline Registers
// ============================================================================
// Description: Pipeline registers between Decode and Execute stages
// ============================================================================

module id_ex_regs (
    input  logic        clk,
    input  logic        rst_n,

    // Control signals
    input  logic        stall_id,
    input  logic        flush_id,
    input  logic        flush_ex,

    // Inputs from ID stage
    input  logic [31:0] if_id_pc,
    input  logic [31:0] if_id_pc_plus_4,
    input  logic [31:0] rs1_data,
    input  logic [31:0] rs2_data,
    input  logic [31:0] imm_id,
    input  logic [4:0]  rs1_addr,
    input  logic [4:0]  rs2_addr,
    input  logic [4:0]  rd_addr_id,
    input  logic [3:0]  alu_op_id,
    input  logic        m_ext_id,
    input  logic [2:0]  m_op_id,
    input  logic        alu_src_id,
    input  logic        mem_read_id,
    input  logic        mem_write_id,
    input  logic [2:0]  mem_size_id,
    input  logic        mem_unsigned_id,
    input  logic        reg_write_id,
    input  logic [1:0]  reg_src_id,
    input  logic        branch_id,
    input  logic        jump_id,
    input  logic        ecall_id,
    input  logic        ebreak_id,
    input  logic        if_id_valid,
    input  logic        if_id_pred_taken,
    input  logic [31:0] if_id_pred_target,

    // Outputs to EX stage
    output logic [31:0] id_ex_pc,
    output logic [31:0] id_ex_pc_plus_4,
    output logic [31:0] id_ex_rs1_data,
    output logic [31:0] id_ex_rs2_data,
    output logic [31:0] id_ex_imm,
    output logic [4:0]  id_ex_rs1_addr,
    output logic [4:0]  id_ex_rs2_addr,
    output logic [4:0]  id_ex_rd_addr,
    output logic [3:0]  id_ex_alu_op,
    output logic        id_ex_m_ext,
    output logic [2:0]  id_ex_m_op,
    output logic        id_ex_alu_src,
    output logic        id_ex_mem_read,
    output logic        id_ex_mem_write,
    output logic [2:0]  id_ex_mem_size,
    output logic        id_ex_mem_unsigned,
    output logic        id_ex_reg_write,
    output logic [1:0]  id_ex_reg_src,
    output logic        id_ex_branch,
    output logic        id_ex_jump,
    output logic        id_ex_ecall,
    output logic        id_ex_ebreak,
    output logic        id_ex_valid,
    output logic        id_ex_pred_taken,
    output logic [31:0] id_ex_pred_target
);

    // ========================================================================
    // Pipeline registers
    // ========================================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            id_ex_pc <= 32'h0;
            id_ex_pc_plus_4 <= 32'h4;
            id_ex_rs1_data <= 32'h0;
            id_ex_rs2_data <= 32'h0;
            id_ex_imm <= 32'h0;
            id_ex_rs1_addr <= 5'h0;
            id_ex_rs2_addr <= 5'h0;
            id_ex_rd_addr <= 5'h0;
            id_ex_alu_op <= 4'h0;
            id_ex_m_ext <= 1'b0;
            id_ex_m_op <= 3'b000;
            id_ex_alu_src <= 1'b0;
            id_ex_mem_read <= 1'b0;
            id_ex_mem_write <= 1'b0;
            id_ex_mem_size <= 3'h0;
            id_ex_mem_unsigned <= 1'b0;
            id_ex_reg_write <= 1'b0;
            id_ex_reg_src <= 2'b00;
            id_ex_branch <= 1'b0;
            id_ex_jump <= 1'b0;
            id_ex_ecall <= 1'b0;
            id_ex_ebreak <= 1'b0;
            id_ex_valid <= 1'b0;
            id_ex_pred_taken <= 1'b0;
            id_ex_pred_target <= 32'h0;
        end else if (flush_id || flush_ex) begin
            // Flush: insert bubble (NOP)
            id_ex_pc <= 32'h0;
            id_ex_pc_plus_4 <= 32'h4;
            id_ex_rs1_data <= 32'h0;
            id_ex_rs2_data <= 32'h0;
            id_ex_imm <= 32'h0;
            id_ex_rs1_addr <= 5'h0;
            id_ex_rs2_addr <= 5'h0;
            id_ex_rd_addr <= 5'h0;
            id_ex_alu_op <= 4'h0;
            id_ex_m_ext <= 1'b0;
            id_ex_m_op <= 3'b000;
            id_ex_alu_src <= 1'b0;
            id_ex_mem_read <= 1'b0;
            id_ex_mem_write <= 1'b0;
            id_ex_mem_size <= 3'h0;
            id_ex_mem_unsigned <= 1'b0;
            id_ex_reg_write <= 1'b0;
            id_ex_reg_src <= 2'b00;
            id_ex_branch <= 1'b0;
            id_ex_jump <= 1'b0;
            id_ex_ecall <= 1'b0;
            id_ex_ebreak <= 1'b0;
            id_ex_valid <= 1'b0;
            id_ex_pred_taken <= 1'b0;
            id_ex_pred_target <= 32'h0;
        end else if (!stall_id) begin
            // Normal operation
            id_ex_pc <= if_id_pc;
            // 关键修复：对于 JAL/JALR 指令，使用当前 ID 阶段的 PC+4
            // 而不是从 IF/ID 传来的 pc_plus_4（可能因早期跳转而错乱）
            if (jump_id && reg_write_id) begin
                id_ex_pc_plus_4 <= if_id_pc + 32'h4;
                // $display("[ID/EX] Latch JAL/JALR: PC=0x%08x, 使用计算的 PC+4=0x%08x", if_id_pc, if_id_pc + 32'h4);
            end else begin
                id_ex_pc_plus_4 <= if_id_pc_plus_4;
            end
            id_ex_rs1_data <= rs1_data;
            id_ex_rs2_data <= rs2_data;
            id_ex_imm <= imm_id;
            id_ex_rs1_addr <= rs1_addr;
            id_ex_rs2_addr <= rs2_addr;
            id_ex_rd_addr <= rd_addr_id;
            id_ex_alu_op <= alu_op_id;
            id_ex_m_ext <= m_ext_id;
            id_ex_m_op <= m_op_id;
            id_ex_alu_src <= alu_src_id;
            id_ex_mem_read <= mem_read_id;
            id_ex_mem_write <= mem_write_id;
            id_ex_mem_size <= mem_size_id;
            id_ex_mem_unsigned <= mem_unsigned_id;
            id_ex_reg_write <= reg_write_id;
            id_ex_reg_src <= reg_src_id;
            // 早期跳转优化：
            // - branch (条件分支) 仍需在 EX 阶段执行，因为需要 ALU 比较
            // - jump (JAL/JALR) 已在 ID 阶段处理，不需要传递到 EX
            id_ex_branch <= branch_id;     // 保留 branch，在 EX 执行
            id_ex_jump <= 1'b0;            // 清零 jump，已在 ID 处理
            id_ex_ecall <= ecall_id;
            id_ex_ebreak <= ebreak_id;
            id_ex_valid <= if_id_valid;
            id_ex_pred_taken <= if_id_pred_taken;
            id_ex_pred_target <= if_id_pred_target;

            // Debug: 追踪 JAL/JALR 指令的 PC+4
            // if ((jump_id || branch_id) && reg_write_id && if_id_valid) begin
            //     $display("[ID/EX] Latch JUMP/BRANCH: PC=0x%08x, PC+4=0x%08x, rd=%0d, reg_src=%0d",
            //              if_id_pc, if_id_pc_plus_4, rd_addr_id, reg_src_id);
            // end

        end
        // else: hold current values when stalled
    end

endmodule
