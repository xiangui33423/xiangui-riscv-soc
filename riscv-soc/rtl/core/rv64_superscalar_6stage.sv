// ============================================================================
// RV64 Dual-Issue Superscalar CPU - 6-Stage Pipeline
// IF → ID → IS → EX → MEM → WB
// ============================================================================

`include "rtl/core/div_newton_raphson.sv"

module rv64_superscalar_6stage #(
    parameter logic [63:0] RESET_PC = 64'h0,
    parameter logic [63:0] HART_ID  = 64'h0
) (
    input  logic        clk,
    input  logic        rst_n,
`ifdef RV64_ENABLE_EXTERNAL_IRQ
    input  logic        external_irq,
    input  logic        timer_irq,
    input  logic        software_irq,
`endif
    input  logic        reservation_inv_valid,
    input  logic [63:0] reservation_inv_addr,
    output logic        lsu_atomic_valid,
    output logic        lsu_atomic_is_write,
    output logic [1:0]  lsu_atomic_kind,

    output logic [63:0] imem_araddr,
    output logic        imem_arvalid,
    input  logic        imem_arready,
    input  logic [127:0] imem_rdata,
    input  logic        imem_rvalid,
    output logic        imem_rready,

    output logic [63:0] dmem_araddr,
    output logic        dmem_arvalid,
    input  logic        dmem_arready,
    input  logic [127:0] dmem_rdata,
    input  logic        dmem_rvalid,
    output logic        dmem_rready,

    output logic [63:0] dmem_awaddr,
    output logic        dmem_awvalid,
    input  logic        dmem_awready,
    output logic [127:0] dmem_wdata,
    output logic        dmem_wvalid,
    input  logic        dmem_wready,
    input  logic        dmem_bvalid,
    output logic        dmem_bready
);

    localparam logic [31:0] INST_NOP = 32'h00000013;
    localparam logic [1:0]  CSR_CMD_NONE = 2'b00;
    localparam logic [1:0]  PRIV_U = 2'b00;
    localparam logic [1:0]  PRIV_S = 2'b01;
    localparam logic [1:0]  PRIV_M = 2'b11;
    localparam logic [63:0] CAUSE_INST_PAGE_FAULT  = 64'd12;
    localparam logic [63:0] CAUSE_LOAD_PAGE_FAULT  = 64'd13;
    localparam logic [63:0] CAUSE_STORE_PAGE_FAULT = 64'd15;
    localparam logic [1:0]  PTW_ACCESS_FETCH = 2'd0;
    localparam logic [1:0]  PTW_ACCESS_LOAD  = 2'd1;
    localparam logic [1:0]  PTW_ACCESS_STORE = 2'd2;
    localparam logic [4:0]  ALU_AUIPC = 5'h0E;
    localparam logic [4:0]  ALU_DIV   = 5'h14;
    localparam logic [4:0]  ALU_DIVU  = 5'h15;
    localparam logic [4:0]  ALU_REM   = 5'h16;
    localparam logic [4:0]  ALU_REMU  = 5'h17;
    localparam logic [4:0]  ALU_DIVW  = 5'h19;
    localparam logic [4:0]  ALU_DIVUW = 5'h1A;
    localparam logic [4:0]  ALU_REMW  = 5'h1B;
    localparam logic [4:0]  ALU_REMUW = 5'h1C;

    // Control
    logic stall, flush;
    logic stall_for_immu, stall_for_dmmu;
    logic stall_for_div;
    logic core_external_irq;
    logic core_timer_irq;
    logic core_software_irq;
    logic [63:0] csr_satp;
    logic sfence_vma_take;

    // IF stage
    logic [63:0] pc, pc_next;
    logic [31:0] inst_0, inst_1;
    logic if_valid;

    // IF/ID
    logic [63:0] if_id_pc;
    logic [31:0] if_id_inst_0, if_id_inst_1;
    logic if_id_valid;
    logic stall_for_data, stall_for_mem, stall_for_replay;
    logic hazard_rs1, hazard_rs2, hazard_rs1_1, hazard_rs2_1;
    logic slot1_present;

    // ID stage - decode only
    logic [4:0] id_rs1_0, id_rs2_0, id_rd_0, id_rs1_1, id_rs2_1, id_rd_1;
    logic [63:0] id_imm_0, id_imm_1;
    logic [4:0] id_alu_op_0, id_alu_op_1;
    logic [4:0] id_atomic_op_0, id_atomic_op_1;
    logic [2:0] id_funct3_0, id_funct3_1;
    logic [11:0] id_csr_addr_0, id_csr_addr_1;
    logic [1:0] id_csr_cmd_0, id_csr_cmd_1;
    logic id_reg_write_0, id_mem_read_0, id_mem_write_0, id_branch_0, id_jump_0, id_jalr_0, id_is_32bit_0, id_use_rs2_0;
    logic id_reg_write_1, id_mem_read_1, id_mem_write_1, id_branch_1, id_jump_1, id_jalr_1, id_is_32bit_1, id_use_rs2_1;
    logic id_atomic_0, id_atomic_1;
    logic id_csr_0, id_csr_1, id_csr_imm_0, id_csr_imm_1;
    logic id_ecall_0, id_ecall_1, id_ebreak_0, id_ebreak_1;
    logic id_mret_0, id_mret_1, id_sret_0, id_sret_1;
    logic id_wfi_0, id_wfi_1, id_sfence_vma_0, id_sfence_vma_1;
    logic id_illegal_0, id_illegal_1;

    // ID/IS
    logic [63:0] id_is_pc;
    logic [31:0] id_is_inst_0, id_is_inst_1;
    logic [4:0] id_is_rs1_0, id_is_rs2_0, id_is_rd_0, id_is_rs1_1, id_is_rs2_1, id_is_rd_1;
    logic [63:0] id_is_imm_0, id_is_imm_1;
    logic [4:0] id_is_alu_op_0, id_is_alu_op_1;
    logic [4:0] id_is_atomic_op_0, id_is_atomic_op_1;
    logic [2:0] id_is_funct3_0, id_is_funct3_1;
    logic [11:0] id_is_csr_addr_0, id_is_csr_addr_1;
    logic [1:0] id_is_csr_cmd_0, id_is_csr_cmd_1;
    logic id_is_reg_write_0, id_is_mem_read_0, id_is_mem_write_0, id_is_branch_0, id_is_jump_0, id_is_jalr_0, id_is_is_32bit_0, id_is_use_rs2_0;
    logic id_is_reg_write_1, id_is_mem_read_1, id_is_mem_write_1, id_is_branch_1, id_is_jump_1, id_is_jalr_1, id_is_is_32bit_1, id_is_use_rs2_1;
    logic id_is_atomic_0, id_is_atomic_1;
    logic id_is_csr_0, id_is_csr_1, id_is_csr_imm_0, id_is_csr_imm_1;
    logic id_is_ecall_0, id_is_ecall_1, id_is_ebreak_0, id_is_ebreak_1;
    logic id_is_mret_0, id_is_mret_1, id_is_sret_0, id_is_sret_1;
    logic id_is_wfi_0, id_is_wfi_1, id_is_sfence_vma_0, id_is_sfence_vma_1;
    logic id_is_illegal_0, id_is_illegal_1;
    logic id_is_valid;

    // IS stage - issue decision
    logic [63:0] is_rs1_data_0, is_rs2_data_0, is_rs1_data_1, is_rs2_data_1;
    logic issue_dual;

    // IS/EX
    logic [63:0] is_ex_pc;
    logic [31:0] is_ex_inst_0, is_ex_inst_1;
    logic [63:0] is_ex_rs1_data_0, is_ex_rs2_data_0, is_ex_imm_0;
    logic [63:0] is_ex_rs1_data_1, is_ex_rs2_data_1, is_ex_imm_1;
    logic [4:0]  is_ex_rs1_idx_0, is_ex_rs1_idx_1;
    logic [4:0]  is_ex_rs2_idx_0, is_ex_rs2_idx_1;
    logic [4:0] is_ex_rd_0, is_ex_rd_1;
    logic [4:0] is_ex_alu_op_0, is_ex_alu_op_1;
    logic [4:0] is_ex_atomic_op_0, is_ex_atomic_op_1;
    logic [2:0] is_ex_funct3_0, is_ex_funct3_1;
    logic [11:0] is_ex_csr_addr_0, is_ex_csr_addr_1;
    logic [1:0] is_ex_csr_cmd_0, is_ex_csr_cmd_1;
    logic is_ex_reg_write_0, is_ex_mem_read_0, is_ex_mem_write_0, is_ex_branch_0, is_ex_jump_0, is_ex_jalr_0, is_ex_is_32bit_0;
    logic is_ex_reg_write_1, is_ex_mem_read_1, is_ex_mem_write_1, is_ex_branch_1, is_ex_jump_1, is_ex_jalr_1, is_ex_is_32bit_1;
    logic is_ex_atomic_0, is_ex_atomic_1;
    logic is_ex_use_rs2_0, is_ex_use_rs2_1;
    logic is_ex_csr_0, is_ex_csr_1, is_ex_csr_imm_0, is_ex_csr_imm_1;
    logic is_ex_ecall_0, is_ex_ecall_1, is_ex_ebreak_0, is_ex_ebreak_1;
    logic is_ex_mret_0, is_ex_mret_1, is_ex_sret_0, is_ex_sret_1;
    logic is_ex_wfi_0, is_ex_wfi_1, is_ex_sfence_vma_0, is_ex_sfence_vma_1;
    logic is_ex_illegal_0, is_ex_illegal_1;
    logic is_ex_valid_0, is_ex_valid_1;

    // EX stage
    logic [63:0] ex_alu_result_0, ex_alu_result_1, ex_result_0, ex_branch_target, ex_branch_target_1;
    logic [63:0] ex_fwd_result_0, ex_fwd_result_1, ex_mem_fwd_result_0, ex_mem_fwd_result_1;
    logic [63:0] ex_rs1_data_1_eff, ex_rs2_data_1_eff;
    logic [63:0] div_result_0;
    logic [63:0] csr_rdata_ex, csr_wdata_ex, csr_trap_vector, csr_trap_return_pc, csr_irq_cause;
    logic [63:0] trap_cause_ex, trap_tval_ex;
    logic [1:0]  csr_cmd_ex;
    logic [1:0]  csr_current_priv;
    logic [1:0]  csr_mem_priv;
    logic        ex_branch_taken, ex_branch_taken_1, trap_take, exception_take, mret_take, sret_take, wfi_enter;
    logic        ex_same_cycle_fwd_0;
    logic        illegal_return, kill_ex0, csr_irq_pending;
    logic [63:0] redirect_target;
    logic        is_ex_div_op_0, is_ex_div_signed_0, is_ex_div_rem_0, is_ex_div_word_0;
    logic        div_start, div_busy, div_done;
    logic [63:0] div_operand_a_0, div_operand_b_0, div_quot_0, div_rem_0;

    // EX/MEM
    logic [63:0] ex_mem_alu_result_0, ex_mem_rs2_data_0, ex_mem_pc;
    logic [63:0] ex_mem_alu_result_1;
    logic [4:0] ex_mem_rd_0, ex_mem_rd_1;
    logic [4:0] ex_mem_atomic_op_0;
    logic [2:0] ex_mem_funct3_0;
    logic ex_mem_reg_write_0, ex_mem_mem_read_0, ex_mem_mem_write_0, ex_mem_jump_0;
    logic ex_mem_reg_write_1, ex_mem_jump_1;
    logic ex_mem_atomic_0;
    logic ex_mem_valid_0, ex_mem_valid_1;

    // MEM stage
    logic [63:0] mem_rdata_out;
    logic mem_ready;

    // MEM/WB
    logic [63:0] mem_wb_result_0, mem_wb_result_1;
    logic [4:0] mem_wb_rd_0, mem_wb_rd_1;
    logic mem_wb_reg_write_0, mem_wb_reg_write_1;
    logic mem_wb_mem_read_0;
    logic mem_wb_valid_0, mem_wb_valid_1;

    // MMU / TLB / PTW
    logic        if_vm_enable, d_vm_enable;
    logic        itlb_hit, dtlb_hit;
    logic [63:0] itlb_paddr, dtlb_paddr;
    logic [7:0]  itlb_flags, dtlb_flags;
    logic [1:0]  itlb_level, dtlb_level;
    logic        itlb_update, dtlb_update;
    logic        tlb_flush;
    logic        ptw_start, ptw_busy, ptw_done, ptw_fault;
    logic        ptw_owner_if;
    logic [1:0]  ptw_access_type;
    logic [43:0] ptw_ppn;
    logic [7:0]  ptw_flags;
    logic [1:0]  ptw_level;
    logic [63:0] ptw_mem_araddr;
    logic        ptw_mem_arvalid, ptw_mem_arready;
    logic [127:0] ptw_mem_rdata;
    logic        ptw_mem_rvalid, ptw_mem_rready;
    logic [63:0] if_phys_addr, dmem_phys_addr;
    logic        if_need_walk, d_need_walk;
    logic        if_page_fault, d_page_fault;
    logic        lsu_busy;

    // Internal LSU <-> external dmem wires (for PTW arbitration)
    logic [63:0] lsu_dmem_araddr;
    logic        lsu_dmem_arvalid;
    logic        lsu_dmem_arready;
    logic [127:0] lsu_dmem_rdata;
    logic        lsu_dmem_rvalid;
    logic        lsu_dmem_rready;
    logic [63:0] lsu_dmem_awaddr;
    logic        lsu_dmem_awvalid;
    logic        lsu_dmem_awready;
    logic [127:0] lsu_dmem_wdata;
    logic        lsu_dmem_wvalid;
    logic        lsu_dmem_wready;
    logic        lsu_dmem_bvalid;
    logic        lsu_dmem_bready;
    logic        is_ex_result_from_mem_0, is_ex_result_from_mem_1;
    logic        ex_mem_result_from_mem_0;
    logic        is_ex_mem_access_0;
    logic        ex_mem_mem_access_0;
    logic        ex_mem_store_like_0;

    // Trap selection including MMU faults
    logic        mem_exception_take, if_exception_take;
    logic        flush_slot0, flush_slot1;
    logic        any_trap_enter;
    logic [63:0] trap_pc_selected, trap_cause_selected, trap_tval_selected;
    logic        wfi_sleep, wfi_wake_event, stall_for_wfi;

`ifdef RV64_ENABLE_EXTERNAL_IRQ
    assign core_external_irq = external_irq;
    assign core_timer_irq = timer_irq;
    assign core_software_irq = software_irq;
`else
    assign core_external_irq = 1'b0;
    assign core_timer_irq = 1'b0;
    assign core_software_irq = 1'b0;
`endif

    assign is_ex_result_from_mem_0 = is_ex_mem_read_0 || is_ex_atomic_0;
    assign is_ex_result_from_mem_1 = is_ex_mem_read_1 || is_ex_atomic_1;
    assign ex_mem_result_from_mem_0 = ex_mem_mem_read_0 || ex_mem_atomic_0;
    assign is_ex_mem_access_0 = is_ex_mem_read_0 || is_ex_mem_write_0 || is_ex_atomic_0;
    assign ex_mem_mem_access_0 = ex_mem_mem_read_0 || ex_mem_mem_write_0 || ex_mem_atomic_0;
    assign ex_mem_store_like_0 = ex_mem_mem_write_0 || ex_mem_atomic_0;

    // ========================================================================
    // IF Stage
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc <= RESET_PC;
        else if (flush) pc <= redirect_target;
        else if (!stall && if_valid) pc <= pc_next;
    end

    assign pc_next = pc + 64'd8;
    assign if_phys_addr = if_vm_enable ? itlb_paddr : pc;
    assign imem_araddr = if_phys_addr;
    assign imem_arvalid = !stall;
    assign imem_rready = 1'b1;
    assign inst_0 = (^imem_rdata[31:0]  === 1'bx) ? INST_NOP : imem_rdata[31:0];
    assign inst_1 = (^imem_rdata[63:32] === 1'bx) ? INST_NOP : imem_rdata[63:32];
    assign if_valid = imem_rvalid && !if_exception_take;

    // IF/ID
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            if_id_pc <= 64'h0;
            if_id_inst_0 <= 32'h0;
            if_id_inst_1 <= 32'h0;
            if_id_valid <= 1'b0;
        end else if (flush) begin
            if_id_valid <= 1'b0;
        end else if (!stall) begin
            if_id_pc <= pc;
            if_id_inst_0 <= inst_0;
            if_id_inst_1 <= inst_1;
            if_id_valid <= if_valid;
        end
    end

    // ========================================================================
    // ID Stage - Dual Decode
    // ========================================================================
    decoder_rv64 u_dec0 (
        .inst(if_id_inst_0), .rd(id_rd_0), .rs1(id_rs1_0), .rs2(id_rs2_0),
        .imm(id_imm_0), .alu_op(id_alu_op_0), .reg_write(id_reg_write_0),
        .mem_read(id_mem_read_0), .mem_write(id_mem_write_0),
        .branch(id_branch_0), .jump(id_jump_0), .jalr(id_jalr_0), .is_32bit(id_is_32bit_0),
        .opcode(), .funct3(id_funct3_0), .funct7(), .use_rs2(id_use_rs2_0),
        .atomic(id_atomic_0), .atomic_op(id_atomic_op_0),
        .csr_op(id_csr_0), .csr_imm(id_csr_imm_0), .csr_cmd(id_csr_cmd_0), .csr_addr(id_csr_addr_0),
        .ecall(id_ecall_0), .ebreak(id_ebreak_0), .mret(id_mret_0), .sret(id_sret_0),
        .wfi(id_wfi_0), .sfence_vma(id_sfence_vma_0), .illegal(id_illegal_0)
    );

    decoder_rv64 u_dec1 (
        .inst(if_id_inst_1), .rd(id_rd_1), .rs1(id_rs1_1), .rs2(id_rs2_1),
        .imm(id_imm_1), .alu_op(id_alu_op_1), .reg_write(id_reg_write_1),
        .mem_read(id_mem_read_1), .mem_write(id_mem_write_1),
        .branch(id_branch_1), .jump(id_jump_1), .jalr(id_jalr_1), .is_32bit(id_is_32bit_1),
        .opcode(), .funct3(id_funct3_1), .funct7(), .use_rs2(id_use_rs2_1),
        .atomic(id_atomic_1), .atomic_op(id_atomic_op_1),
        .csr_op(id_csr_1), .csr_imm(id_csr_imm_1), .csr_cmd(id_csr_cmd_1), .csr_addr(id_csr_addr_1),
        .ecall(id_ecall_1), .ebreak(id_ebreak_1), .mret(id_mret_1), .sret(id_sret_1),
        .wfi(id_wfi_1), .sfence_vma(id_sfence_vma_1), .illegal(id_illegal_1)
    );

    // ID/IS
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            id_is_pc <= 64'h0;
            id_is_inst_0 <= 32'h0; id_is_inst_1 <= 32'h0;
            id_is_rs1_0 <= 5'h0; id_is_rs2_0 <= 5'h0; id_is_rd_0 <= 5'h0;
            id_is_rs1_1 <= 5'h0; id_is_rs2_1 <= 5'h0; id_is_rd_1 <= 5'h0;
            id_is_imm_0 <= 64'h0; id_is_imm_1 <= 64'h0;
            id_is_alu_op_0 <= 4'h0; id_is_alu_op_1 <= 4'h0;
            id_is_atomic_op_0 <= 5'h0; id_is_atomic_op_1 <= 5'h0;
            id_is_funct3_0 <= 3'h0; id_is_funct3_1 <= 3'h0;
            id_is_csr_addr_0 <= 12'h0; id_is_csr_addr_1 <= 12'h0;
            id_is_csr_cmd_0 <= CSR_CMD_NONE; id_is_csr_cmd_1 <= CSR_CMD_NONE;
            id_is_reg_write_0 <= 1'b0; id_is_reg_write_1 <= 1'b0;
            id_is_mem_read_0 <= 1'b0; id_is_mem_write_0 <= 1'b0;
            id_is_mem_read_1 <= 1'b0; id_is_mem_write_1 <= 1'b0;
            id_is_atomic_0 <= 1'b0; id_is_atomic_1 <= 1'b0;
            id_is_branch_0 <= 1'b0; id_is_jump_0 <= 1'b0; id_is_jalr_0 <= 1'b0;
            id_is_branch_1 <= 1'b0; id_is_jump_1 <= 1'b0; id_is_jalr_1 <= 1'b0;
            id_is_is_32bit_0 <= 1'b0; id_is_is_32bit_1 <= 1'b0;
            id_is_use_rs2_0 <= 1'b0; id_is_use_rs2_1 <= 1'b0;
            id_is_csr_0 <= 1'b0; id_is_csr_1 <= 1'b0;
            id_is_csr_imm_0 <= 1'b0; id_is_csr_imm_1 <= 1'b0;
            id_is_ecall_0 <= 1'b0; id_is_ecall_1 <= 1'b0;
            id_is_ebreak_0 <= 1'b0; id_is_ebreak_1 <= 1'b0;
            id_is_mret_0 <= 1'b0; id_is_mret_1 <= 1'b0;
            id_is_sret_0 <= 1'b0; id_is_sret_1 <= 1'b0;
            id_is_wfi_0 <= 1'b0; id_is_wfi_1 <= 1'b0;
            id_is_sfence_vma_0 <= 1'b0; id_is_sfence_vma_1 <= 1'b0;
            id_is_illegal_0 <= 1'b0; id_is_illegal_1 <= 1'b0;
            id_is_valid <= 1'b0;
        end else if (flush) begin
            id_is_pc <= 64'h0;
            id_is_inst_0 <= 32'h0; id_is_inst_1 <= 32'h0;
            id_is_rs1_0 <= 5'h0; id_is_rs2_0 <= 5'h0; id_is_rd_0 <= 5'h0;
            id_is_rs1_1 <= 5'h0; id_is_rs2_1 <= 5'h0; id_is_rd_1 <= 5'h0;
            id_is_imm_0 <= 64'h0; id_is_imm_1 <= 64'h0;
            id_is_alu_op_0 <= 4'h0; id_is_alu_op_1 <= 4'h0;
            id_is_atomic_op_0 <= 5'h0; id_is_atomic_op_1 <= 5'h0;
            id_is_funct3_0 <= 3'h0; id_is_funct3_1 <= 3'h0;
            id_is_csr_addr_0 <= 12'h0; id_is_csr_addr_1 <= 12'h0;
            id_is_csr_cmd_0 <= CSR_CMD_NONE; id_is_csr_cmd_1 <= CSR_CMD_NONE;
            id_is_reg_write_0 <= 1'b0; id_is_reg_write_1 <= 1'b0;
            id_is_mem_read_0 <= 1'b0; id_is_mem_write_0 <= 1'b0;
            id_is_mem_read_1 <= 1'b0; id_is_mem_write_1 <= 1'b0;
            id_is_atomic_0 <= 1'b0; id_is_atomic_1 <= 1'b0;
            id_is_branch_0 <= 1'b0; id_is_jump_0 <= 1'b0; id_is_jalr_0 <= 1'b0;
            id_is_branch_1 <= 1'b0; id_is_jump_1 <= 1'b0; id_is_jalr_1 <= 1'b0;
            id_is_is_32bit_0 <= 1'b0; id_is_is_32bit_1 <= 1'b0;
            id_is_use_rs2_0 <= 1'b0; id_is_use_rs2_1 <= 1'b0;
            id_is_csr_0 <= 1'b0; id_is_csr_1 <= 1'b0;
            id_is_csr_imm_0 <= 1'b0; id_is_csr_imm_1 <= 1'b0;
            id_is_ecall_0 <= 1'b0; id_is_ecall_1 <= 1'b0;
            id_is_ebreak_0 <= 1'b0; id_is_ebreak_1 <= 1'b0;
            id_is_mret_0 <= 1'b0; id_is_mret_1 <= 1'b0;
            id_is_sret_0 <= 1'b0; id_is_sret_1 <= 1'b0;
            id_is_wfi_0 <= 1'b0; id_is_wfi_1 <= 1'b0;
            id_is_sfence_vma_0 <= 1'b0; id_is_sfence_vma_1 <= 1'b0;
            id_is_illegal_0 <= 1'b0; id_is_illegal_1 <= 1'b0;
            id_is_valid <= 1'b0;
        end else if (stall_for_replay) begin
            id_is_pc <= id_is_pc + 64'd4;
            id_is_inst_0 <= id_is_inst_1; id_is_inst_1 <= INST_NOP;
            id_is_rs1_0 <= id_is_rs1_1; id_is_rs2_0 <= id_is_rs2_1; id_is_rd_0 <= id_is_rd_1;
            id_is_rs1_1 <= 5'h0; id_is_rs2_1 <= 5'h0; id_is_rd_1 <= 5'h0;
            id_is_imm_0 <= id_is_imm_1; id_is_imm_1 <= 64'h0;
            id_is_alu_op_0 <= id_is_alu_op_1; id_is_alu_op_1 <= 4'h0;
            id_is_atomic_op_0 <= id_is_atomic_op_1; id_is_atomic_op_1 <= 5'h0;
            id_is_funct3_0 <= id_is_funct3_1; id_is_funct3_1 <= 3'h0;
            id_is_csr_addr_0 <= id_is_csr_addr_1; id_is_csr_addr_1 <= 12'h0;
            id_is_csr_cmd_0 <= id_is_csr_cmd_1; id_is_csr_cmd_1 <= CSR_CMD_NONE;
            id_is_reg_write_0 <= id_is_reg_write_1; id_is_reg_write_1 <= 1'b0;
            id_is_mem_read_0 <= id_is_mem_read_1; id_is_mem_write_0 <= id_is_mem_write_1;
            id_is_mem_read_1 <= 1'b0; id_is_mem_write_1 <= 1'b0;
            id_is_atomic_0 <= id_is_atomic_1; id_is_atomic_1 <= 1'b0;
            id_is_branch_0 <= id_is_branch_1; id_is_jump_0 <= id_is_jump_1; id_is_jalr_0 <= id_is_jalr_1;
            id_is_branch_1 <= 1'b0; id_is_jump_1 <= 1'b0; id_is_jalr_1 <= 1'b0;
            id_is_is_32bit_0 <= id_is_is_32bit_1; id_is_is_32bit_1 <= 1'b0;
            id_is_use_rs2_0 <= id_is_use_rs2_1; id_is_use_rs2_1 <= 1'b0;
            id_is_csr_0 <= id_is_csr_1; id_is_csr_1 <= 1'b0;
            id_is_csr_imm_0 <= id_is_csr_imm_1; id_is_csr_imm_1 <= 1'b0;
            id_is_ecall_0 <= id_is_ecall_1; id_is_ecall_1 <= 1'b0;
            id_is_ebreak_0 <= id_is_ebreak_1; id_is_ebreak_1 <= 1'b0;
            id_is_mret_0 <= id_is_mret_1; id_is_mret_1 <= 1'b0;
            id_is_sret_0 <= id_is_sret_1; id_is_sret_1 <= 1'b0;
            id_is_wfi_0 <= id_is_wfi_1; id_is_wfi_1 <= 1'b0;
            id_is_sfence_vma_0 <= id_is_sfence_vma_1; id_is_sfence_vma_1 <= 1'b0;
            id_is_illegal_0 <= id_is_illegal_1; id_is_illegal_1 <= 1'b0;
            id_is_valid <= 1'b1;
        end else if (!stall) begin
            id_is_pc <= if_id_pc;
            id_is_inst_0 <= if_id_inst_0; id_is_inst_1 <= if_id_inst_1;
            id_is_rs1_0 <= id_rs1_0; id_is_rs2_0 <= id_rs2_0; id_is_rd_0 <= id_rd_0;
            id_is_rs1_1 <= id_rs1_1; id_is_rs2_1 <= id_rs2_1; id_is_rd_1 <= id_rd_1;
            id_is_imm_0 <= id_imm_0; id_is_imm_1 <= id_imm_1;
            id_is_alu_op_0 <= id_alu_op_0; id_is_alu_op_1 <= id_alu_op_1;
            id_is_atomic_op_0 <= id_atomic_op_0; id_is_atomic_op_1 <= id_atomic_op_1;
            id_is_funct3_0 <= id_funct3_0; id_is_funct3_1 <= id_funct3_1;
            id_is_csr_addr_0 <= id_csr_addr_0; id_is_csr_addr_1 <= id_csr_addr_1;
            id_is_csr_cmd_0 <= id_csr_cmd_0; id_is_csr_cmd_1 <= id_csr_cmd_1;
            id_is_reg_write_0 <= id_reg_write_0; id_is_reg_write_1 <= id_reg_write_1;
            id_is_mem_read_0 <= id_mem_read_0; id_is_mem_write_0 <= id_mem_write_0;
            id_is_mem_read_1 <= id_mem_read_1; id_is_mem_write_1 <= id_mem_write_1;
            id_is_atomic_0 <= id_atomic_0; id_is_atomic_1 <= id_atomic_1;
            id_is_branch_0 <= id_branch_0; id_is_jump_0 <= id_jump_0; id_is_jalr_0 <= id_jalr_0;
            id_is_branch_1 <= id_branch_1; id_is_jump_1 <= id_jump_1; id_is_jalr_1 <= id_jalr_1;
            id_is_is_32bit_0 <= id_is_32bit_0; id_is_is_32bit_1 <= id_is_32bit_1;
            id_is_use_rs2_0 <= id_use_rs2_0; id_is_use_rs2_1 <= id_use_rs2_1;
            id_is_csr_0 <= id_csr_0; id_is_csr_1 <= id_csr_1;
            id_is_csr_imm_0 <= id_csr_imm_0; id_is_csr_imm_1 <= id_csr_imm_1;
            id_is_ecall_0 <= id_ecall_0; id_is_ecall_1 <= id_ecall_1;
            id_is_ebreak_0 <= id_ebreak_0; id_is_ebreak_1 <= id_ebreak_1;
            id_is_mret_0 <= id_mret_0; id_is_mret_1 <= id_mret_1;
            id_is_sret_0 <= id_sret_0; id_is_sret_1 <= id_sret_1;
            id_is_wfi_0 <= id_wfi_0; id_is_wfi_1 <= id_wfi_1;
            id_is_sfence_vma_0 <= id_sfence_vma_0; id_is_sfence_vma_1 <= id_sfence_vma_1;
            id_is_illegal_0 <= id_illegal_0; id_is_illegal_1 <= id_illegal_1;
            id_is_valid <= if_id_valid;
        end
    end

    // ========================================================================
    // IS Stage - Issue Logic + Register Read
    // ========================================================================
    register_file_rv64 u_regfile (
        .clk(clk), .rst_n(rst_n),
        .rs1_addr(id_is_rs1_0), .rs1_data(is_rs1_data_0),
        .rs2_addr(id_is_rs2_0), .rs2_data(is_rs2_data_0),
        .rs1_addr_1(id_is_rs1_1), .rs1_data_1(is_rs1_data_1),
        .rs2_addr_1(id_is_rs2_1), .rs2_data_1(is_rs2_data_1),
        .rd_addr(mem_wb_rd_0), .rd_data(mem_wb_result_0),
        .reg_write(mem_wb_reg_write_0 && mem_wb_valid_0),
        .rd_addr_1(mem_wb_rd_1), .rd_data_1(mem_wb_result_1),
        .reg_write_1(mem_wb_reg_write_1 && mem_wb_valid_1)
    );

    assign slot1_present = id_is_valid && (id_is_inst_1 != INST_NOP);
    assign if_vm_enable = (csr_current_priv != PRIV_M) && (csr_satp[63:60] == 4'h8);
    assign d_vm_enable  = (csr_mem_priv    != PRIV_M) && (csr_satp[63:60] == 4'h8);
    assign tlb_flush = sfence_vma_take;

    tlb_rv64 u_itlb (
        .clk(clk),
        .rst_n(rst_n),
        .vaddr(pc),
        .lookup_en(if_vm_enable && !flush),
        .hit(itlb_hit),
        .paddr(itlb_paddr),
        .pte_flags(itlb_flags),
        .page_level(itlb_level),
        .update_en(itlb_update),
        .vpn_in(pc[38:12]),
        .ppn_in(ptw_ppn),
        .flags_in(ptw_flags),
        .level_in(ptw_level),
        .flush(tlb_flush)
    );

    tlb_rv64 u_dtlb (
        .clk(clk),
        .rst_n(rst_n),
        .vaddr(ex_mem_alu_result_0),
        .lookup_en(d_vm_enable && ex_mem_valid_0 && (ex_mem_mem_read_0 || ex_mem_mem_write_0)),
        .hit(dtlb_hit),
        .paddr(dtlb_paddr),
        .pte_flags(dtlb_flags),
        .page_level(dtlb_level),
        .update_en(dtlb_update),
        .vpn_in(ex_mem_alu_result_0[38:12]),
        .ppn_in(ptw_ppn),
        .flags_in(ptw_flags),
        .level_in(ptw_level),
        .flush(tlb_flush)
    );

    ptw_rv64 u_ptw (
        .clk(clk),
        .rst_n(rst_n),
        .vaddr(d_need_walk ? ex_mem_alu_result_0 : pc),
        .satp(csr_satp),
        .access_type(ptw_access_type),
        .start(ptw_start),
        .busy(ptw_busy),
        .done(ptw_done),
        .fault(ptw_fault),
        .ppn_out(ptw_ppn),
        .flags_out(ptw_flags),
        .level_out(ptw_level),
        .mem_araddr(ptw_mem_araddr),
        .mem_arvalid(ptw_mem_arvalid),
        .mem_arready(ptw_mem_arready),
        .mem_rdata(ptw_mem_rdata),
        .mem_rvalid(ptw_mem_rvalid),
        .mem_rready(ptw_mem_rready)
    );

    csr_unit #(
        .HART_ID(HART_ID)
    ) u_csr (
        .clk(clk),
        .rst_n(rst_n),
        .csr_addr(is_ex_csr_addr_0),
        .csr_wdata(csr_wdata_ex),
        .csr_cmd(csr_cmd_ex),
        .csr_rdata(csr_rdata_ex),
        .timer_irq(core_timer_irq),
        .external_irq(core_external_irq),
        .software_irq(core_software_irq),
        .trap_enter(any_trap_enter),
        .trap_pc(trap_pc_selected),
        .trap_cause(trap_cause_selected),
        .trap_tval(trap_tval_selected),
        .mret(mret_take),
        .sret(sret_take),
        .irq_pending(csr_irq_pending),
        .irq_cause(csr_irq_cause),
        .trap_vector(csr_trap_vector),
        .trap_return_pc(csr_trap_return_pc),
        .mepc_value(),
        .satp_value(csr_satp),
        .current_priv(csr_current_priv),
        .mem_priv(csr_mem_priv)
    );

    always_comb begin
        hazard_rs1 = 1'b0;
        hazard_rs2 = 1'b0;
        hazard_rs1_1 = 1'b0;
        hazard_rs2_1 = 1'b0;

        // Only true load-use hazards need an interlock here. ALU results are
        // forwarded directly from the current EX stage / EX-MEM / MEM-WB path.
        // Loads and atomics still need to wait until the value reaches MEM/WB.
        // Lane 0 hazards
        if (id_is_rs1_0 != 0 && id_is_valid) begin
            if ((is_ex_result_from_mem_0 && is_ex_valid_0 && is_ex_rd_0 == id_is_rs1_0) ||
                (is_ex_result_from_mem_1 && is_ex_valid_1 && is_ex_rd_1 == id_is_rs1_0) ||
                (ex_mem_result_from_mem_0 && ex_mem_valid_0 && !mem_ready && ex_mem_rd_0 == id_is_rs1_0))
                hazard_rs1 = 1'b1;
        end

        if (id_is_use_rs2_0 && id_is_rs2_0 != 0 && id_is_valid) begin
            if ((is_ex_result_from_mem_0 && is_ex_valid_0 && is_ex_rd_0 == id_is_rs2_0) ||
                (is_ex_result_from_mem_1 && is_ex_valid_1 && is_ex_rd_1 == id_is_rs2_0) ||
                (ex_mem_result_from_mem_0 && ex_mem_valid_0 && !mem_ready && ex_mem_rd_0 == id_is_rs2_0))
                hazard_rs2 = 1'b1;
        end

        // Lane 1 hazards
        if (slot1_present && id_is_rs1_1 != 0) begin
            if ((is_ex_result_from_mem_0 && is_ex_valid_0 && is_ex_rd_0 == id_is_rs1_1) ||
                (is_ex_result_from_mem_1 && is_ex_valid_1 && is_ex_rd_1 == id_is_rs1_1) ||
                (ex_mem_result_from_mem_0 && ex_mem_valid_0 && !mem_ready && ex_mem_rd_0 == id_is_rs1_1))
                hazard_rs1_1 = 1'b1;
        end

        if (slot1_present && id_is_use_rs2_1 && id_is_rs2_1 != 0) begin
            if ((is_ex_result_from_mem_0 && is_ex_valid_0 && is_ex_rd_0 == id_is_rs2_1) ||
                (is_ex_result_from_mem_1 && is_ex_valid_1 && is_ex_rd_1 == id_is_rs2_1) ||
                (ex_mem_result_from_mem_0 && ex_mem_valid_0 && !mem_ready && ex_mem_rd_0 == id_is_rs2_1))
                hazard_rs2_1 = 1'b1;
        end

        stall_for_data =
            (hazard_rs1 || hazard_rs2) ||
            (issue_dual && (hazard_rs1_1 || hazard_rs2_1));
    end

    // MMU walk ownership / update pulses
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ptw_owner_if <= 1'b0;
        end else if (ptw_start) begin
            ptw_owner_if <= !d_need_walk;
        end
    end

    assign itlb_update = ptw_done && !ptw_fault && ptw_owner_if;
    assign dtlb_update = ptw_done && !ptw_fault && !ptw_owner_if;
    assign if_page_fault = ptw_done && ptw_fault && ptw_owner_if;
    assign d_page_fault = ptw_done && ptw_fault && !ptw_owner_if;
    assign dmem_phys_addr = d_vm_enable ? dtlb_paddr : ex_mem_alu_result_0;

    assign d_need_walk = d_vm_enable && ex_mem_valid_0 && ex_mem_mem_access_0 && !dtlb_hit && !ptw_busy;
    assign if_need_walk = if_vm_enable && !itlb_hit && !ptw_busy && !lsu_busy &&
                          !(ex_mem_valid_0 && ex_mem_mem_access_0) &&
                          !d_need_walk && !stall_for_data;
    assign ptw_access_type = d_need_walk ? (ex_mem_store_like_0 ? PTW_ACCESS_STORE : PTW_ACCESS_LOAD) : PTW_ACCESS_FETCH;
    assign ptw_start = d_need_walk || if_need_walk;

    // The LSU is single-ported and non-pipelined. Once it starts serving a
    // load/store request, the older EX/MEM contents must be held until the
    // transaction completes; otherwise newer instructions can overwrite EX/MEM
    // before MEM/WB sees the result.
    assign stall_for_dmmu = d_vm_enable && ex_mem_valid_0 && ex_mem_mem_access_0 && !dtlb_hit && !d_page_fault;
    assign stall_for_mem = (!mem_ready) || stall_for_dmmu;
    assign stall_for_replay = id_is_valid && slot1_present && !issue_dual &&
                              !stall_for_data && !stall_for_mem && !stall_for_div;
    assign stall_for_immu = if_vm_enable && !itlb_hit && !if_page_fault && !stall_for_data && !stall_for_mem && !stall_for_replay;
    assign wfi_wake_event = csr_irq_pending || core_external_irq || core_timer_irq || core_software_irq;
    assign stall_for_wfi = wfi_sleep && !wfi_wake_event;
    assign stall = stall_for_data || stall_for_mem || stall_for_replay || stall_for_immu || stall_for_div || stall_for_wfi;

    // Data forwarding logic
    logic [63:0] fwd_rs1_data_0, fwd_rs2_data_0, fwd_rs1_data_1, fwd_rs2_data_1;
    always_comb begin
        // Lane 0 forwarding
        if (is_ex_reg_write_1 && is_ex_valid_1 && !is_ex_result_from_mem_1 &&
                 is_ex_rd_1 != 0 && is_ex_rd_1 == id_is_rs1_0)
            fwd_rs1_data_0 = ex_fwd_result_1;
        else if (is_ex_reg_write_0 && is_ex_valid_0 && !is_ex_result_from_mem_0 &&
            is_ex_rd_0 != 0 && is_ex_rd_0 == id_is_rs1_0)
            fwd_rs1_data_0 = ex_fwd_result_0;
        else if (ex_mem_reg_write_1 && ex_mem_valid_1 &&
                 ex_mem_rd_1 != 0 && ex_mem_rd_1 == id_is_rs1_0)
            fwd_rs1_data_0 = ex_mem_fwd_result_1;
        else if (ex_mem_result_from_mem_0 && ex_mem_valid_0 && mem_ready &&
                 ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs1_0)
            fwd_rs1_data_0 = mem_rdata_out;
        else if (ex_mem_reg_write_0 && ex_mem_valid_0 && !ex_mem_result_from_mem_0 &&
            ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs1_0)
            fwd_rs1_data_0 = ex_mem_fwd_result_0;
        else if (mem_wb_reg_write_1 && mem_wb_valid_1 && mem_wb_rd_1 != 0 && mem_wb_rd_1 == id_is_rs1_0)
            fwd_rs1_data_0 = mem_wb_result_1;
        else if (mem_wb_reg_write_0 && mem_wb_valid_0 && mem_wb_rd_0 != 0 && mem_wb_rd_0 == id_is_rs1_0)
            fwd_rs1_data_0 = mem_wb_result_0;
        else
            fwd_rs1_data_0 = is_rs1_data_0;

        if (is_ex_reg_write_1 && is_ex_valid_1 && !is_ex_result_from_mem_1 &&
                 is_ex_rd_1 != 0 && is_ex_rd_1 == id_is_rs2_0)
            fwd_rs2_data_0 = ex_fwd_result_1;
        else if (is_ex_reg_write_0 && is_ex_valid_0 && !is_ex_result_from_mem_0 &&
            is_ex_rd_0 != 0 && is_ex_rd_0 == id_is_rs2_0)
            fwd_rs2_data_0 = ex_fwd_result_0;
        else if (ex_mem_reg_write_1 && ex_mem_valid_1 &&
                 ex_mem_rd_1 != 0 && ex_mem_rd_1 == id_is_rs2_0)
            fwd_rs2_data_0 = ex_mem_fwd_result_1;
        else if (ex_mem_result_from_mem_0 && ex_mem_valid_0 && mem_ready &&
                 ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs2_0)
            fwd_rs2_data_0 = mem_rdata_out;
        else if (ex_mem_reg_write_0 && ex_mem_valid_0 && !ex_mem_result_from_mem_0 &&
            ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs2_0)
            fwd_rs2_data_0 = ex_mem_fwd_result_0;
        else if (mem_wb_reg_write_1 && mem_wb_valid_1 && mem_wb_rd_1 != 0 && mem_wb_rd_1 == id_is_rs2_0)
            fwd_rs2_data_0 = mem_wb_result_1;
        else if (mem_wb_reg_write_0 && mem_wb_valid_0 && mem_wb_rd_0 != 0 && mem_wb_rd_0 == id_is_rs2_0)
            fwd_rs2_data_0 = mem_wb_result_0;
        else
            fwd_rs2_data_0 = is_rs2_data_0;

        // Lane 1 forwarding
        if (is_ex_reg_write_1 && is_ex_valid_1 && !is_ex_result_from_mem_1 &&
                 is_ex_rd_1 != 0 && is_ex_rd_1 == id_is_rs1_1)
            fwd_rs1_data_1 = ex_fwd_result_1;
        else if (is_ex_reg_write_0 && is_ex_valid_0 && !is_ex_result_from_mem_0 &&
            is_ex_rd_0 != 0 && is_ex_rd_0 == id_is_rs1_1)
            fwd_rs1_data_1 = ex_fwd_result_0;
        else if (ex_mem_reg_write_1 && ex_mem_valid_1 &&
                 ex_mem_rd_1 != 0 && ex_mem_rd_1 == id_is_rs1_1)
            fwd_rs1_data_1 = ex_mem_fwd_result_1;
        else if (ex_mem_result_from_mem_0 && ex_mem_valid_0 && mem_ready &&
                 ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs1_1)
            fwd_rs1_data_1 = mem_rdata_out;
        else if (ex_mem_reg_write_0 && ex_mem_valid_0 && !ex_mem_result_from_mem_0 &&
            ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs1_1)
            fwd_rs1_data_1 = ex_mem_fwd_result_0;
        else if (mem_wb_reg_write_1 && mem_wb_valid_1 && mem_wb_rd_1 != 0 && mem_wb_rd_1 == id_is_rs1_1)
            fwd_rs1_data_1 = mem_wb_result_1;
        else if (mem_wb_reg_write_0 && mem_wb_valid_0 && mem_wb_rd_0 != 0 && mem_wb_rd_0 == id_is_rs1_1)
            fwd_rs1_data_1 = mem_wb_result_0;
        else
            fwd_rs1_data_1 = is_rs1_data_1;

        if (is_ex_reg_write_1 && is_ex_valid_1 && !is_ex_result_from_mem_1 &&
                 is_ex_rd_1 != 0 && is_ex_rd_1 == id_is_rs2_1)
            fwd_rs2_data_1 = ex_fwd_result_1;
        else if (is_ex_reg_write_0 && is_ex_valid_0 && !is_ex_result_from_mem_0 &&
            is_ex_rd_0 != 0 && is_ex_rd_0 == id_is_rs2_1)
            fwd_rs2_data_1 = ex_fwd_result_0;
        else if (ex_mem_reg_write_1 && ex_mem_valid_1 &&
                 ex_mem_rd_1 != 0 && ex_mem_rd_1 == id_is_rs2_1)
            fwd_rs2_data_1 = ex_mem_fwd_result_1;
        else if (ex_mem_result_from_mem_0 && ex_mem_valid_0 && mem_ready &&
                 ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs2_1)
            fwd_rs2_data_1 = mem_rdata_out;
        else if (ex_mem_reg_write_0 && ex_mem_valid_0 && !ex_mem_result_from_mem_0 &&
            ex_mem_rd_0 != 0 && ex_mem_rd_0 == id_is_rs2_1)
            fwd_rs2_data_1 = ex_mem_fwd_result_0;
        else if (mem_wb_reg_write_1 && mem_wb_valid_1 && mem_wb_rd_1 != 0 && mem_wb_rd_1 == id_is_rs2_1)
            fwd_rs2_data_1 = mem_wb_result_1;
        else if (mem_wb_reg_write_0 && mem_wb_valid_0 && mem_wb_rd_0 != 0 && mem_wb_rd_0 == id_is_rs2_1)
            fwd_rs2_data_1 = mem_wb_result_0;
        else
            fwd_rs2_data_1 = is_rs2_data_1;
    end

    issue_logic u_issue (
        .inst0(id_is_inst_0), .inst1(id_is_inst_1),
        .rs1_0(id_is_rs1_0), .rs2_0(id_is_rs2_0), .rd_0(id_is_rd_0),
        .rs1_1(id_is_rs1_1), .rs2_1(id_is_rs2_1), .rd_1(id_is_rd_1),
        .mem_op_0(id_is_mem_read_0 || id_is_mem_write_0 || id_is_atomic_0),
        .mem_op_1(id_is_mem_read_1 || id_is_mem_write_1 || id_is_atomic_1),
        .branch_0(id_is_branch_0 || id_is_jump_0),
        .branch_1(id_is_branch_1 || id_is_jump_1),
        .system_0(id_is_csr_0 || id_is_ecall_0 || id_is_ebreak_0 || id_is_mret_0 ||
                  id_is_sret_0 || id_is_wfi_0 || id_is_sfence_vma_0 || id_is_illegal_0),
        .system_1(id_is_csr_1 || id_is_ecall_1 || id_is_ebreak_1 || id_is_mret_1 ||
                  id_is_sret_1 || id_is_wfi_1 || id_is_sfence_vma_1 || id_is_illegal_1),
        .issue_dual(issue_dual), .stall_inst1()
    );

    // IS/EX
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            is_ex_pc <= 64'h0;
            is_ex_inst_0 <= 32'h0; is_ex_inst_1 <= 32'h0;
            is_ex_rs1_data_0 <= 64'h0; is_ex_rs2_data_0 <= 64'h0; is_ex_imm_0 <= 64'h0;
            is_ex_rs1_data_1 <= 64'h0; is_ex_rs2_data_1 <= 64'h0; is_ex_imm_1 <= 64'h0;
            is_ex_rs1_idx_0 <= 5'h0; is_ex_rs1_idx_1 <= 5'h0;
            is_ex_rs2_idx_0 <= 5'h0; is_ex_rs2_idx_1 <= 5'h0;
            is_ex_rd_0 <= 5'h0; is_ex_rd_1 <= 5'h0;
            is_ex_alu_op_0 <= 4'h0; is_ex_alu_op_1 <= 4'h0;
            is_ex_atomic_op_0 <= 5'h0; is_ex_atomic_op_1 <= 5'h0;
            is_ex_funct3_0 <= 3'h0; is_ex_funct3_1 <= 3'h0;
            is_ex_csr_addr_0 <= 12'h0; is_ex_csr_addr_1 <= 12'h0;
            is_ex_csr_cmd_0 <= CSR_CMD_NONE; is_ex_csr_cmd_1 <= CSR_CMD_NONE;
            is_ex_reg_write_0 <= 1'b0; is_ex_reg_write_1 <= 1'b0;
            is_ex_mem_read_0 <= 1'b0; is_ex_mem_write_0 <= 1'b0;
            is_ex_mem_read_1 <= 1'b0; is_ex_mem_write_1 <= 1'b0;
            is_ex_atomic_0 <= 1'b0; is_ex_atomic_1 <= 1'b0;
            is_ex_branch_0 <= 1'b0; is_ex_jump_0 <= 1'b0; is_ex_jalr_0 <= 1'b0;
            is_ex_branch_1 <= 1'b0; is_ex_jump_1 <= 1'b0; is_ex_jalr_1 <= 1'b0;
            is_ex_is_32bit_0 <= 1'b0; is_ex_is_32bit_1 <= 1'b0;
            is_ex_use_rs2_0 <= 1'b0; is_ex_use_rs2_1 <= 1'b0;
            is_ex_csr_0 <= 1'b0; is_ex_csr_1 <= 1'b0;
            is_ex_csr_imm_0 <= 1'b0; is_ex_csr_imm_1 <= 1'b0;
            is_ex_ecall_0 <= 1'b0; is_ex_ecall_1 <= 1'b0;
            is_ex_ebreak_0 <= 1'b0; is_ex_ebreak_1 <= 1'b0;
            is_ex_mret_0 <= 1'b0; is_ex_mret_1 <= 1'b0;
            is_ex_sret_0 <= 1'b0; is_ex_sret_1 <= 1'b0;
            is_ex_wfi_0 <= 1'b0; is_ex_wfi_1 <= 1'b0;
            is_ex_sfence_vma_0 <= 1'b0; is_ex_sfence_vma_1 <= 1'b0;
            is_ex_illegal_0 <= 1'b0; is_ex_illegal_1 <= 1'b0;
            is_ex_valid_0 <= 1'b0; is_ex_valid_1 <= 1'b0;
        end else if (flush) begin
            is_ex_pc <= 64'h0;
            is_ex_inst_0 <= 32'h0; is_ex_inst_1 <= 32'h0;
            is_ex_rs1_data_0 <= 64'h0; is_ex_rs2_data_0 <= 64'h0; is_ex_imm_0 <= 64'h0;
            is_ex_rs1_data_1 <= 64'h0; is_ex_rs2_data_1 <= 64'h0; is_ex_imm_1 <= 64'h0;
            is_ex_rs1_idx_0 <= 5'h0; is_ex_rs1_idx_1 <= 5'h0;
            is_ex_rs2_idx_0 <= 5'h0; is_ex_rs2_idx_1 <= 5'h0;
            is_ex_rd_0 <= 5'h0; is_ex_rd_1 <= 5'h0;
            is_ex_alu_op_0 <= 4'h0; is_ex_alu_op_1 <= 4'h0;
            is_ex_atomic_op_0 <= 5'h0; is_ex_atomic_op_1 <= 5'h0;
            is_ex_funct3_0 <= 3'h0; is_ex_funct3_1 <= 3'h0;
            is_ex_csr_addr_0 <= 12'h0; is_ex_csr_addr_1 <= 12'h0;
            is_ex_csr_cmd_0 <= CSR_CMD_NONE; is_ex_csr_cmd_1 <= CSR_CMD_NONE;
            is_ex_reg_write_0 <= 1'b0; is_ex_reg_write_1 <= 1'b0;
            is_ex_mem_read_0 <= 1'b0; is_ex_mem_write_0 <= 1'b0;
            is_ex_mem_read_1 <= 1'b0; is_ex_mem_write_1 <= 1'b0;
            is_ex_atomic_0 <= 1'b0; is_ex_atomic_1 <= 1'b0;
            is_ex_branch_0 <= 1'b0; is_ex_jump_0 <= 1'b0; is_ex_jalr_0 <= 1'b0;
            is_ex_branch_1 <= 1'b0; is_ex_jump_1 <= 1'b0; is_ex_jalr_1 <= 1'b0;
            is_ex_is_32bit_0 <= 1'b0; is_ex_is_32bit_1 <= 1'b0;
            is_ex_use_rs2_0 <= 1'b0; is_ex_use_rs2_1 <= 1'b0;
            is_ex_csr_0 <= 1'b0; is_ex_csr_1 <= 1'b0;
            is_ex_csr_imm_0 <= 1'b0; is_ex_csr_imm_1 <= 1'b0;
            is_ex_ecall_0 <= 1'b0; is_ex_ecall_1 <= 1'b0;
            is_ex_ebreak_0 <= 1'b0; is_ex_ebreak_1 <= 1'b0;
            is_ex_mret_0 <= 1'b0; is_ex_mret_1 <= 1'b0;
            is_ex_sret_0 <= 1'b0; is_ex_sret_1 <= 1'b0;
            is_ex_wfi_0 <= 1'b0; is_ex_wfi_1 <= 1'b0;
            is_ex_sfence_vma_0 <= 1'b0; is_ex_sfence_vma_1 <= 1'b0;
            is_ex_illegal_0 <= 1'b0; is_ex_illegal_1 <= 1'b0;
            is_ex_valid_0 <= 1'b0; is_ex_valid_1 <= 1'b0;
        end else if (stall_for_div) begin
            // Hold the current EX contents while the multi-cycle divider runs.
        end else if (stall_for_replay) begin
            is_ex_pc <= id_is_pc;
            is_ex_inst_0 <= id_is_inst_0; is_ex_inst_1 <= INST_NOP;
            is_ex_rs1_data_0 <= fwd_rs1_data_0; is_ex_rs2_data_0 <= fwd_rs2_data_0;
            is_ex_imm_0 <= id_is_imm_0;
            is_ex_rs1_data_1 <= 64'h0; is_ex_rs2_data_1 <= 64'h0; is_ex_imm_1 <= 64'h0;
            is_ex_rs1_idx_0 <= id_is_rs1_0; is_ex_rs1_idx_1 <= 5'h0;
            is_ex_rs2_idx_0 <= id_is_rs2_0; is_ex_rs2_idx_1 <= 5'h0;
            is_ex_rd_0 <= id_is_rd_0; is_ex_rd_1 <= 5'h0;
            is_ex_alu_op_0 <= id_is_alu_op_0; is_ex_alu_op_1 <= 4'h0;
            is_ex_atomic_op_0 <= id_is_atomic_op_0; is_ex_atomic_op_1 <= 5'h0;
            is_ex_funct3_0 <= id_is_funct3_0; is_ex_funct3_1 <= 3'h0;
            is_ex_csr_addr_0 <= id_is_csr_addr_0; is_ex_csr_addr_1 <= 12'h0;
            is_ex_csr_cmd_0 <= id_is_csr_cmd_0; is_ex_csr_cmd_1 <= CSR_CMD_NONE;
            is_ex_reg_write_0 <= id_is_reg_write_0; is_ex_reg_write_1 <= 1'b0;
            is_ex_mem_read_0 <= id_is_mem_read_0; is_ex_mem_write_0 <= id_is_mem_write_0;
            is_ex_mem_read_1 <= 1'b0; is_ex_mem_write_1 <= 1'b0;
            is_ex_atomic_0 <= id_is_atomic_0; is_ex_atomic_1 <= 1'b0;
            is_ex_branch_0 <= id_is_branch_0; is_ex_jump_0 <= id_is_jump_0; is_ex_jalr_0 <= id_is_jalr_0;
            is_ex_branch_1 <= 1'b0; is_ex_jump_1 <= 1'b0; is_ex_jalr_1 <= 1'b0;
            is_ex_is_32bit_0 <= id_is_is_32bit_0; is_ex_is_32bit_1 <= 1'b0;
            is_ex_use_rs2_0 <= id_is_use_rs2_0; is_ex_use_rs2_1 <= 1'b0;
            is_ex_csr_0 <= id_is_csr_0; is_ex_csr_1 <= 1'b0;
            is_ex_csr_imm_0 <= id_is_csr_imm_0; is_ex_csr_imm_1 <= 1'b0;
            is_ex_ecall_0 <= id_is_ecall_0; is_ex_ecall_1 <= 1'b0;
            is_ex_ebreak_0 <= id_is_ebreak_0; is_ex_ebreak_1 <= 1'b0;
            is_ex_mret_0 <= id_is_mret_0; is_ex_mret_1 <= 1'b0;
            is_ex_sret_0 <= id_is_sret_0; is_ex_sret_1 <= 1'b0;
            is_ex_wfi_0 <= id_is_wfi_0; is_ex_wfi_1 <= 1'b0;
            is_ex_sfence_vma_0 <= id_is_sfence_vma_0; is_ex_sfence_vma_1 <= 1'b0;
            is_ex_illegal_0 <= id_is_illegal_0; is_ex_illegal_1 <= 1'b0;
            is_ex_valid_0 <= id_is_valid; is_ex_valid_1 <= 1'b0;
        end else if (stall_for_data && !stall_for_mem) begin
            // Insert a bubble into EX while upstream stages are stalled.
            // Otherwise the producer remains in IS/EX forever and the
            // hazard detector keeps seeing the same dependency.
            is_ex_inst_0 <= 32'h0; is_ex_inst_1 <= 32'h0;
            is_ex_reg_write_0 <= 1'b0; is_ex_reg_write_1 <= 1'b0;
            is_ex_mem_read_0 <= 1'b0; is_ex_mem_write_0 <= 1'b0;
            is_ex_mem_read_1 <= 1'b0; is_ex_mem_write_1 <= 1'b0;
            is_ex_atomic_0 <= 1'b0; is_ex_atomic_1 <= 1'b0;
            is_ex_branch_0 <= 1'b0; is_ex_jump_0 <= 1'b0; is_ex_jalr_0 <= 1'b0;
            is_ex_branch_1 <= 1'b0; is_ex_jump_1 <= 1'b0; is_ex_jalr_1 <= 1'b0;
            is_ex_use_rs2_0 <= 1'b0; is_ex_use_rs2_1 <= 1'b0;
            is_ex_csr_0 <= 1'b0; is_ex_csr_1 <= 1'b0;
            is_ex_csr_imm_0 <= 1'b0; is_ex_csr_imm_1 <= 1'b0;
            is_ex_ecall_0 <= 1'b0; is_ex_ecall_1 <= 1'b0;
            is_ex_ebreak_0 <= 1'b0; is_ex_ebreak_1 <= 1'b0;
            is_ex_mret_0 <= 1'b0; is_ex_mret_1 <= 1'b0;
            is_ex_sret_0 <= 1'b0; is_ex_sret_1 <= 1'b0;
            is_ex_wfi_0 <= 1'b0; is_ex_wfi_1 <= 1'b0;
            is_ex_sfence_vma_0 <= 1'b0; is_ex_sfence_vma_1 <= 1'b0;
            is_ex_illegal_0 <= 1'b0; is_ex_illegal_1 <= 1'b0;
            is_ex_valid_0 <= 1'b0; is_ex_valid_1 <= 1'b0;
        end else if (!stall_for_mem) begin
            is_ex_pc <= id_is_pc;
            is_ex_inst_0 <= id_is_inst_0; is_ex_inst_1 <= id_is_inst_1;
            is_ex_rs1_data_0 <= fwd_rs1_data_0; is_ex_rs2_data_0 <= fwd_rs2_data_0;
            is_ex_imm_0 <= id_is_imm_0;
            is_ex_rs1_data_1 <= fwd_rs1_data_1; is_ex_rs2_data_1 <= fwd_rs2_data_1;
            is_ex_imm_1 <= id_is_imm_1;
            is_ex_rs1_idx_0 <= id_is_rs1_0; is_ex_rs1_idx_1 <= id_is_rs1_1;
            is_ex_rs2_idx_0 <= id_is_rs2_0; is_ex_rs2_idx_1 <= id_is_rs2_1;
            is_ex_rd_0 <= id_is_rd_0; is_ex_rd_1 <= id_is_rd_1;
            is_ex_alu_op_0 <= id_is_alu_op_0; is_ex_alu_op_1 <= id_is_alu_op_1;
            is_ex_atomic_op_0 <= id_is_atomic_op_0; is_ex_atomic_op_1 <= issue_dual ? id_is_atomic_op_1 : 5'h0;
            is_ex_funct3_0 <= id_is_funct3_0; is_ex_funct3_1 <= id_is_funct3_1;
            is_ex_csr_addr_0 <= id_is_csr_addr_0; is_ex_csr_addr_1 <= id_is_csr_addr_1;
            is_ex_csr_cmd_0 <= id_is_csr_cmd_0; is_ex_csr_cmd_1 <= issue_dual ? id_is_csr_cmd_1 : CSR_CMD_NONE;
            is_ex_reg_write_0 <= id_is_reg_write_0; is_ex_reg_write_1 <= id_is_reg_write_1;
            is_ex_mem_read_0 <= id_is_mem_read_0; is_ex_mem_write_0 <= id_is_mem_write_0;
            is_ex_mem_read_1 <= issue_dual ? id_is_mem_read_1 : 1'b0;
            is_ex_mem_write_1 <= issue_dual ? id_is_mem_write_1 : 1'b0;
            is_ex_atomic_0 <= id_is_atomic_0; is_ex_atomic_1 <= issue_dual ? id_is_atomic_1 : 1'b0;
            is_ex_branch_0 <= id_is_branch_0; is_ex_jump_0 <= id_is_jump_0; is_ex_jalr_0 <= id_is_jalr_0;
            is_ex_branch_1 <= issue_dual ? id_is_branch_1 : 1'b0;
            is_ex_jump_1 <= issue_dual ? id_is_jump_1 : 1'b0;
            is_ex_jalr_1 <= issue_dual ? id_is_jalr_1 : 1'b0;
            is_ex_is_32bit_0 <= id_is_is_32bit_0; is_ex_is_32bit_1 <= issue_dual ? id_is_is_32bit_1 : 1'b0;
            is_ex_use_rs2_0 <= id_is_use_rs2_0; is_ex_use_rs2_1 <= issue_dual ? id_is_use_rs2_1 : 1'b0;
            is_ex_csr_0 <= id_is_csr_0; is_ex_csr_1 <= issue_dual ? id_is_csr_1 : 1'b0;
            is_ex_csr_imm_0 <= id_is_csr_imm_0; is_ex_csr_imm_1 <= issue_dual ? id_is_csr_imm_1 : 1'b0;
            is_ex_ecall_0 <= id_is_ecall_0; is_ex_ecall_1 <= issue_dual ? id_is_ecall_1 : 1'b0;
            is_ex_ebreak_0 <= id_is_ebreak_0; is_ex_ebreak_1 <= issue_dual ? id_is_ebreak_1 : 1'b0;
            is_ex_mret_0 <= id_is_mret_0; is_ex_mret_1 <= issue_dual ? id_is_mret_1 : 1'b0;
            is_ex_sret_0 <= id_is_sret_0; is_ex_sret_1 <= issue_dual ? id_is_sret_1 : 1'b0;
            is_ex_wfi_0 <= id_is_wfi_0; is_ex_wfi_1 <= issue_dual ? id_is_wfi_1 : 1'b0;
            is_ex_sfence_vma_0 <= id_is_sfence_vma_0; is_ex_sfence_vma_1 <= issue_dual ? id_is_sfence_vma_1 : 1'b0;
            is_ex_illegal_0 <= id_is_illegal_0; is_ex_illegal_1 <= issue_dual ? id_is_illegal_1 : 1'b0;
            is_ex_valid_0 <= id_is_valid; is_ex_valid_1 <= id_is_valid && slot1_present && issue_dual;
        end
    end

    // ========================================================================
    // EX Stage - Dual ALU
    // ========================================================================
    logic [63:0] alu_a_0, alu_b_0, alu_a_1, alu_b_1;
    assign alu_a_0 = (is_ex_alu_op_0 == ALU_AUIPC) ? is_ex_pc : is_ex_rs1_data_0;  // AUIPC uses PC
    assign alu_b_0 = (is_ex_branch_0 || (is_ex_use_rs2_0 && !is_ex_mem_write_0 && !is_ex_atomic_0)) ? is_ex_rs2_data_0 : is_ex_imm_0;
    assign ex_same_cycle_fwd_0 = is_ex_valid_0 && is_ex_valid_1 && is_ex_reg_write_0 &&
                                 (is_ex_rd_0 != 5'h0) &&
                                 !is_ex_result_from_mem_0 && !is_ex_mem_write_0 &&
                                 !is_ex_branch_0 && !is_ex_jump_0 && !is_ex_jalr_0 &&
                                 !is_ex_csr_0 && !is_ex_ecall_0 && !is_ex_ebreak_0 &&
                                 !is_ex_mret_0 && !is_ex_sret_0 && !is_ex_wfi_0 &&
                                 !is_ex_sfence_vma_0 && !is_ex_illegal_0;
    assign ex_rs1_data_1_eff = (ex_same_cycle_fwd_0 && (is_ex_rs1_idx_1 == is_ex_rd_0)) ?
                               ex_alu_result_0 : is_ex_rs1_data_1;
    assign ex_rs2_data_1_eff = (ex_same_cycle_fwd_0 && (is_ex_rs2_idx_1 == is_ex_rd_0)) ?
                               ex_alu_result_0 : is_ex_rs2_data_1;
    assign alu_a_1 = (is_ex_alu_op_1 == ALU_AUIPC) ? (is_ex_pc + 64'd4) : ex_rs1_data_1_eff;
    assign alu_b_1 = (is_ex_branch_1 || (is_ex_use_rs2_1 && !is_ex_mem_write_1 && !is_ex_atomic_1)) ? ex_rs2_data_1_eff : is_ex_imm_1;

    function automatic logic is_div_op(input logic [4:0] alu_op);
        begin
            case (alu_op)
                ALU_DIV, ALU_DIVU, ALU_REM, ALU_REMU,
                ALU_DIVW, ALU_DIVUW, ALU_REMW, ALU_REMUW: is_div_op = 1'b1;
                default: is_div_op = 1'b0;
            endcase
        end
    endfunction

    function automatic logic is_div_signed(input logic [4:0] alu_op);
        begin
            case (alu_op)
                ALU_DIV, ALU_REM, ALU_DIVW, ALU_REMW: is_div_signed = 1'b1;
                default: is_div_signed = 1'b0;
            endcase
        end
    endfunction

    function automatic logic is_div_rem(input logic [4:0] alu_op);
        begin
            case (alu_op)
                ALU_REM, ALU_REMU, ALU_REMW, ALU_REMUW: is_div_rem = 1'b1;
                default: is_div_rem = 1'b0;
            endcase
        end
    endfunction

    function automatic logic is_div_word(input logic [4:0] alu_op);
        begin
            case (alu_op)
                ALU_DIVW, ALU_DIVUW, ALU_REMW, ALU_REMUW: is_div_word = 1'b1;
                default: is_div_word = 1'b0;
            endcase
        end
    endfunction

    assign is_ex_div_op_0     = is_ex_valid_0 && is_div_op(is_ex_alu_op_0);
    assign is_ex_div_signed_0 = is_div_signed(is_ex_alu_op_0);
    assign is_ex_div_rem_0    = is_div_rem(is_ex_alu_op_0);
    assign is_ex_div_word_0   = is_div_word(is_ex_alu_op_0);

    assign div_operand_a_0 =
        is_ex_div_word_0 ?
        (is_ex_div_signed_0 ? {{32{alu_a_0[31]}}, alu_a_0[31:0]} : {32'h0, alu_a_0[31:0]}) :
        alu_a_0;
    assign div_operand_b_0 =
        is_ex_div_word_0 ?
        (is_ex_div_signed_0 ? {{32{alu_b_0[31]}}, alu_b_0[31:0]} : {32'h0, alu_b_0[31:0]}) :
        alu_b_0;

    assign div_start = is_ex_div_op_0 && !div_busy && !div_done;
    assign stall_for_div = div_busy || div_start;

    dual_alu_rv64 u_alu (
        .operand_a0(alu_a_0), .operand_b0(alu_b_0),
        .alu_op0(is_ex_alu_op_0), .is_32bit_0(is_ex_is_32bit_0), .branch_0(is_ex_branch_0), .result0(ex_alu_result_0),
        .operand_a1(alu_a_1), .operand_b1(alu_b_1),
        .alu_op1(is_ex_alu_op_1), .is_32bit_1(is_ex_is_32bit_1), .branch_1(is_ex_branch_1), .result1(ex_alu_result_1)
    );

    div_newton_raphson #(
        .WIDTH(64),
        .ITERATIONS(4)
    ) u_div_newton_raphson (
        .clk(clk),
        .rst_n(rst_n),
        .start(div_start),
        .is_signed(is_ex_div_signed_0),
        .dividend(div_operand_a_0),
        .divisor(div_operand_b_0),
        .busy(div_busy),
        .done(div_done),
        .quotient(div_quot_0),
        .remainder(div_rem_0)
    );

    assign div_result_0 =
        is_ex_div_word_0 ?
        {{32{(is_ex_div_rem_0 ? div_rem_0[31] : div_quot_0[31])}},
         (is_ex_div_rem_0 ? div_rem_0[31:0] : div_quot_0[31:0])} :
        (is_ex_div_rem_0 ? div_rem_0 : div_quot_0);

    assign csr_wdata_ex = is_ex_csr_imm_0 ? {59'h0, is_ex_rs1_idx_0} : is_ex_rs1_data_0;
    assign csr_cmd_ex = (is_ex_valid_0 && is_ex_csr_0 && !stall_for_mem && !stall_for_div) ? is_ex_csr_cmd_0 : CSR_CMD_NONE;
    assign ex_result_0 = is_ex_csr_0 ? csr_rdata_ex :
                         is_ex_div_op_0 ? div_result_0 :
                         ex_alu_result_0;
    assign ex_fwd_result_0 = is_ex_jump_0 ? (is_ex_pc + 64'd4) : ex_result_0;
    assign ex_fwd_result_1 = is_ex_jump_1 ? (is_ex_pc + 64'd8) : ex_alu_result_1;
    assign ex_branch_target = is_ex_jalr_0 ? ((is_ex_rs1_data_0 + is_ex_imm_0) & ~64'd1) : (is_ex_pc + is_ex_imm_0);
    assign ex_branch_target_1 = is_ex_jalr_1 ? ((ex_rs1_data_1_eff + is_ex_imm_1) & ~64'd1) :
                                               ((is_ex_pc + 64'd4) + is_ex_imm_1);
    // A control-flow instruction sitting in EX while MEM is stalled must wait
    // until EX/MEM can accept it; otherwise the redirect happens immediately,
    // but the instruction itself is dropped before its link/result can reach WB.
    assign ex_branch_taken = is_ex_valid_0 && !stall_for_mem && !stall_for_div &&
                             ((is_ex_branch_0 && ex_alu_result_0[0]) || is_ex_jump_0);
    assign ex_branch_taken_1 = is_ex_valid_1 && !stall_for_mem && !stall_for_div &&
                               ((is_ex_branch_1 && ex_alu_result_1[0]) || is_ex_jump_1);
    assign illegal_return =
        is_ex_valid_0 && !stall_for_mem && !stall_for_div &&
        ((is_ex_mret_0 && (csr_current_priv != PRIV_M)) ||
         (is_ex_sret_0 && (csr_current_priv != PRIV_S)));
    assign trap_cause_ex =
        is_ex_ecall_0  ? ((csr_current_priv == PRIV_U) ? 64'd8 :
                          (csr_current_priv == PRIV_S) ? 64'd9 :
                          64'd11) :
        is_ex_ebreak_0 ? 64'd3  :
        (is_ex_illegal_0 || illegal_return) ? 64'd2 :
        csr_irq_cause;
    assign trap_tval_ex =
        (is_ex_illegal_0 || illegal_return) ?
        {32'h0, is_ex_inst_0} : 64'h0;
    assign sfence_vma_take = is_ex_valid_0 && is_ex_sfence_vma_0 && !stall_for_mem && !stall_for_div;
    assign mret_take = is_ex_valid_0 && is_ex_mret_0 && !stall_for_mem && !stall_for_div && (csr_current_priv == PRIV_M);
    assign sret_take = is_ex_valid_0 && is_ex_sret_0 && !stall_for_mem && !stall_for_div && (csr_current_priv == PRIV_S);
    assign wfi_enter = is_ex_valid_0 && is_ex_wfi_0 && !stall_for_mem && !stall_for_div && !csr_irq_pending;
    assign exception_take = is_ex_valid_0 && !stall_for_mem && !stall_for_div &&
                            (is_ex_ecall_0 || is_ex_ebreak_0 || is_ex_illegal_0 ||
                             illegal_return);
    assign trap_take = csr_irq_pending && is_ex_valid_0 && !stall_for_mem && !stall_for_div &&
                       !exception_take && !mret_take && !sret_take && !sfence_vma_take;
    assign mem_exception_take = d_page_fault && ex_mem_valid_0 && ex_mem_mem_access_0;
    assign if_exception_take = if_page_fault;
    assign any_trap_enter = mem_exception_take || exception_take || trap_take || if_exception_take;

    always_comb begin
        trap_pc_selected = is_ex_pc;
        trap_cause_selected = trap_cause_ex;
        trap_tval_selected = trap_tval_ex;
        if (mem_exception_take) begin
            trap_pc_selected = ex_mem_pc;
            trap_cause_selected = ex_mem_store_like_0 ? CAUSE_STORE_PAGE_FAULT : CAUSE_LOAD_PAGE_FAULT;
            trap_tval_selected = ex_mem_alu_result_0;
        end else if (exception_take || trap_take) begin
            trap_pc_selected = is_ex_pc;
            trap_cause_selected = trap_cause_ex;
            trap_tval_selected = trap_tval_ex;
        end else if (if_exception_take) begin
            trap_pc_selected = pc;
            trap_cause_selected = CAUSE_INST_PAGE_FAULT;
            trap_tval_selected = pc;
        end
    end

    assign kill_ex0 = exception_take || trap_take || mret_take || sret_take || sfence_vma_take || wfi_enter;
    assign flush_slot0 = ex_branch_taken || any_trap_enter || mret_take || sret_take || sfence_vma_take || wfi_enter;
    assign flush_slot1 = ex_branch_taken_1;
    assign redirect_target = any_trap_enter ? csr_trap_vector :
                             (mret_take || sret_take) ? csr_trap_return_pc :
                             wfi_enter ? (is_ex_pc + 64'd4) :
                             sfence_vma_take ? (is_ex_pc + 64'd4) :
                             ex_branch_taken ? ex_branch_target :
                             ex_branch_target_1;
    assign flush = flush_slot0 || flush_slot1;
    assign ex_mem_fwd_result_0 = ex_mem_jump_0 ? (ex_mem_pc + 64'd4) : ex_mem_alu_result_0;
    assign ex_mem_fwd_result_1 = ex_mem_jump_1 ? (ex_mem_pc + 64'd8) : ex_mem_alu_result_1;

    // EX/MEM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ex_mem_alu_result_0 <= 64'h0; ex_mem_alu_result_1 <= 64'h0;
            ex_mem_rs2_data_0 <= 64'h0; ex_mem_pc <= 64'h0;
            ex_mem_rd_0 <= 5'h0; ex_mem_rd_1 <= 5'h0;
            ex_mem_atomic_op_0 <= 5'h0;
            ex_mem_funct3_0 <= 3'h0;
            ex_mem_reg_write_0 <= 1'b0; ex_mem_reg_write_1 <= 1'b0;
            ex_mem_mem_read_0 <= 1'b0; ex_mem_mem_write_0 <= 1'b0;
            ex_mem_atomic_0 <= 1'b0;
            ex_mem_jump_0 <= 1'b0; ex_mem_jump_1 <= 1'b0;
            ex_mem_valid_0 <= 1'b0; ex_mem_valid_1 <= 1'b0;
        end else if (!stall_for_mem && !stall_for_div) begin
            ex_mem_alu_result_0 <= ex_result_0; ex_mem_alu_result_1 <= ex_alu_result_1;
            ex_mem_rs2_data_0 <= is_ex_rs2_data_0; ex_mem_pc <= is_ex_pc;
            ex_mem_rd_0 <= is_ex_rd_0; ex_mem_rd_1 <= is_ex_rd_1;
            ex_mem_atomic_op_0 <= is_ex_atomic_op_0;
            ex_mem_funct3_0 <= is_ex_funct3_0;
            ex_mem_reg_write_0 <= is_ex_reg_write_0; ex_mem_reg_write_1 <= is_ex_reg_write_1;
            ex_mem_mem_read_0 <= is_ex_mem_read_0; ex_mem_mem_write_0 <= is_ex_mem_write_0;
            ex_mem_atomic_0 <= is_ex_atomic_0;
            ex_mem_jump_0 <= is_ex_jump_0; ex_mem_jump_1 <= is_ex_jump_1;
            ex_mem_valid_0 <= is_ex_valid_0 && !kill_ex0;
            ex_mem_valid_1 <= is_ex_valid_1 && !flush_slot0;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wfi_sleep <= 1'b0;
        end else if (wfi_wake_event) begin
            wfi_sleep <= 1'b0;
        end else if (wfi_enter) begin
            wfi_sleep <= 1'b1;
        end
    end

    // ========================================================================
    // MEM Stage
    // ========================================================================
    lsu_rv64 u_lsu (
        .clk(clk), .rst_n(rst_n),
        .mem_read(ex_mem_valid_0 && ex_mem_mem_read_0 && !stall_for_dmmu && !mem_exception_take),
        .mem_write(ex_mem_valid_0 && ex_mem_mem_write_0 && !stall_for_dmmu && !mem_exception_take),
        .atomic_valid(ex_mem_valid_0 && ex_mem_atomic_0 && !stall_for_dmmu && !mem_exception_take),
        .atomic_op(ex_mem_atomic_op_0),
        .addr(dmem_phys_addr), .wdata(ex_mem_rs2_data_0), .funct3(ex_mem_funct3_0),
        .reservation_inv_valid(reservation_inv_valid),
        .reservation_inv_addr(reservation_inv_addr),
        .rdata(mem_rdata_out), .ready(mem_ready), .busy(lsu_busy),
        .atomic_active(lsu_atomic_valid),
        .atomic_is_write(lsu_atomic_is_write),
        .atomic_kind(lsu_atomic_kind),
        .axi_araddr(lsu_dmem_araddr), .axi_arvalid(lsu_dmem_arvalid), .axi_arready(lsu_dmem_arready),
        .axi_rdata(lsu_dmem_rdata), .axi_rvalid(lsu_dmem_rvalid), .axi_rready(lsu_dmem_rready),
        .axi_awaddr(lsu_dmem_awaddr), .axi_awvalid(lsu_dmem_awvalid), .axi_awready(lsu_dmem_awready),
        .axi_wdata(lsu_dmem_wdata), .axi_wvalid(lsu_dmem_wvalid), .axi_wready(lsu_dmem_wready),
        .axi_bvalid(lsu_dmem_bvalid), .axi_bready(lsu_dmem_bready)
    );

    assign dmem_araddr  = ptw_busy ? ptw_mem_araddr  : lsu_dmem_araddr;
    assign dmem_arvalid = ptw_busy ? ptw_mem_arvalid : lsu_dmem_arvalid;
    assign dmem_rready  = ptw_busy ? ptw_mem_rready  : lsu_dmem_rready;
    assign dmem_awaddr  = ptw_busy ? 64'h0          : lsu_dmem_awaddr;
    assign dmem_awvalid = ptw_busy ? 1'b0           : lsu_dmem_awvalid;
    assign dmem_wdata   = ptw_busy ? 128'h0         : lsu_dmem_wdata;
    assign dmem_wvalid  = ptw_busy ? 1'b0           : lsu_dmem_wvalid;
    assign dmem_bready  = ptw_busy ? 1'b0           : lsu_dmem_bready;

    assign lsu_dmem_arready = ptw_busy ? 1'b0 : dmem_arready;
    assign lsu_dmem_rdata   = dmem_rdata;
    assign lsu_dmem_rvalid  = ptw_busy ? 1'b0 : dmem_rvalid;
    assign lsu_dmem_awready = ptw_busy ? 1'b0 : dmem_awready;
    assign lsu_dmem_wready  = ptw_busy ? 1'b0 : dmem_wready;
    assign lsu_dmem_bvalid  = ptw_busy ? 1'b0 : dmem_bvalid;

    assign ptw_mem_arready = ptw_busy ? dmem_arready : 1'b0;
    assign ptw_mem_rdata   = dmem_rdata;
    assign ptw_mem_rvalid  = ptw_busy ? dmem_rvalid : 1'b0;

    // MEM/WB
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_wb_result_0 <= 64'h0; mem_wb_result_1 <= 64'h0;
            mem_wb_rd_0 <= 5'h0; mem_wb_rd_1 <= 5'h0;
            mem_wb_reg_write_0 <= 1'b0; mem_wb_reg_write_1 <= 1'b0;
            mem_wb_mem_read_0 <= 1'b0;
            mem_wb_valid_0 <= 1'b0; mem_wb_valid_1 <= 1'b0;
        end else if (mem_exception_take) begin
            mem_wb_result_0 <= 64'h0; mem_wb_result_1 <= 64'h0;
            mem_wb_rd_0 <= 5'h0; mem_wb_rd_1 <= 5'h0;
            mem_wb_reg_write_0 <= 1'b0; mem_wb_reg_write_1 <= 1'b0;
            mem_wb_mem_read_0 <= 1'b0;
            mem_wb_valid_0 <= 1'b0; mem_wb_valid_1 <= 1'b0;
        end else if (mem_ready) begin
            mem_wb_result_0 <= ex_mem_result_from_mem_0 ? mem_rdata_out :
                               ex_mem_jump_0 ? (ex_mem_pc + 64'd4) : ex_mem_alu_result_0;
            mem_wb_result_1 <= ex_mem_jump_1 ? (ex_mem_pc + 64'd8) : ex_mem_alu_result_1;
            mem_wb_rd_0 <= ex_mem_rd_0; mem_wb_rd_1 <= ex_mem_rd_1;
            mem_wb_reg_write_0 <= ex_mem_reg_write_0; mem_wb_reg_write_1 <= ex_mem_reg_write_1;
            mem_wb_mem_read_0 <= ex_mem_result_from_mem_0;
            mem_wb_valid_0 <= ex_mem_valid_0; mem_wb_valid_1 <= ex_mem_valid_1;
        end
    end

endmodule
