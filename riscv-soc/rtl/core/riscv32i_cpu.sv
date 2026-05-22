// ============================================================================
// RISC-V 32I CPU Top Module
// ============================================================================
// Description: Top-level module of the RISC-V 32I 5-stage pipeline CPU
// Author: Auto-generated
// Date: 2026-02-15
// ============================================================================

module riscv32i_cpu #(
    // Basic parameters
    parameter XLEN = 32,
    parameter ILEN = 32,
    parameter ADDR_WIDTH = 32,

    // AXI parameters
    parameter AXI_ADDR_WIDTH = 32,
    parameter AXI_DATA_WIDTH = 32,

    // Optimization parameters
    parameter ENABLE_FORWARDING = 1,
    parameter ENABLE_MISALIGN_TRAP = 1, 
    parameter RESET_VECTOR = 32'h0000_0000,

    // Cache parameters
    parameter ENABLE_ICACHE  = 1,
    parameter ENABLE_DCACHE  = 1,
    parameter ICACHE_SIZE    = 2048,    // ICache size in bytes
    parameter DCACHE_SIZE    = 4192,    // DCache size in bytes
    parameter CACHE_WAYS     = 2,      // ICache set-associativity
    parameter CACHE_LINE     = 16,     // ICache cacheline bytes
    parameter DCACHE_WAYS    = 2,      // DCache set-associativity
    parameter DCACHE_LINE    = 16      // DCache cacheline bytes
) (
    // Clock and reset
    input  logic        clk,
    input  logic        rst_n,

    // Instruction AXI4-Lite interface (Read-only)
    output logic [31:0] i_axi_araddr,
    output logic [2:0]  i_axi_arprot,
    output logic        i_axi_arvalid,
    input  logic        i_axi_arready,
    input  logic [127:0] i_axi_rdata,
    input  logic [1:0]  i_axi_rresp,
    input  logic        i_axi_rvalid,
    output logic        i_axi_rready,

    // Data AXI4-Lite interface (Read/Write)
    // Read address channel
    output logic [31:0] d_axi_araddr,
    output logic [2:0]  d_axi_arprot,
    output logic        d_axi_arvalid,
    input  logic        d_axi_arready,
    // Read data channel
    input  logic [127:0] d_axi_rdata,
    input  logic [1:0]  d_axi_rresp,
    input  logic        d_axi_rvalid,
    output logic        d_axi_rready,
    // Write address channel
    output logic [31:0] d_axi_awaddr,
    output logic [2:0]  d_axi_awprot,
    output logic        d_axi_awvalid,
    input  logic        d_axi_awready,
    // Write data channel
    output logic [127:0] d_axi_wdata,
    output logic [15:0]  d_axi_wstrb,
    output logic        d_axi_wvalid,
    input  logic        d_axi_wready,
    // Write response channel
    input  logic [1:0]  d_axi_bresp,
    input  logic        d_axi_bvalid,
    output logic        d_axi_bready,

    // Exception outputs
    output logic        inst_addr_misaligned,
    output logic        illegal_inst,
    output logic        load_addr_misaligned,
    output logic        store_addr_misaligned,
    output logic        ecall_exception,
    output logic        ebreak_exception,

    // Debug outputs (optional)
    output logic [31:0] debug_pc,
    output logic [31:0] debug_inst,

    // Performance counter output
    output logic        wb_inst_commit,      // high for one cycle each time an instruction commits
    output logic        perf_icache_stall,   // cycle where IF is blocked by ICache miss
    output logic        perf_dcache_stall,   // cycle where pipeline is frozen by DCache miss
    output logic        perf_data_stall,     // cycle stalled by data hazard (load-use / JALR)
    output logic        perf_ctrl_flush,     // cycle where IF slot is flushed by control hazard
    output logic        perf_muldiv_stall,   // cycle where EX is frozen by div/mul operation
    output logic        perf_branch,         // cycle where a branch instruction resolves in EX
    output logic        perf_btb_miss        // cycle where BTB prediction was wrong
);

    // ========================================================================
    // Internal signals
    // ========================================================================

    // IF stage signals
    logic [31:0] pc_if;
    logic [31:0] pc_plus_4_if;
    logic [31:0] instruction_if;
    logic        if_valid;

    // IF stage BTB outputs
    logic        if_pred_taken;
    logic [31:0] if_pred_target;

    // IF/ID pipeline registers
    logic [31:0] if_id_pc;
    logic [31:0] if_id_pc_plus_4;
    logic [31:0] if_id_inst;
    logic        if_id_valid;
    logic        if_id_pred_taken;      // Prediction result for EX verification
    logic [31:0] if_id_pred_target;     // Predicted target for EX verification

    // ID stage signals
    logic [4:0]  rs1_addr;
    logic [4:0]  rs2_addr;
    logic [31:0] rs1_data;
    logic [31:0] rs2_data;
    logic [4:0]  rd_addr_id;
    logic [31:0] imm_id;

    // ID control signals
    logic [3:0]  alu_op_id;
    logic        m_ext_id;
    logic [2:0]  m_op_id;
    logic        alu_src_id;
    logic        mem_read_id;
    logic        mem_write_id;
    logic [2:0]  mem_size_id;
    logic        mem_unsigned_id;
    logic        reg_write_id;
    logic [1:0]  reg_src_id;
    logic        branch_id;
    logic        jump_id;
    logic        ecall_id;
    logic        ebreak_id;

    // Early jump signals from ID stage
    logic        jump_id_early;
    logic [31:0] jump_target_id;
    logic        jalr_id_early;

    // ID/EX pipeline registers
    logic [31:0] id_ex_pc;
    logic [31:0] id_ex_pc_plus_4;
    logic [31:0] id_ex_rs1_data;
    logic [31:0] id_ex_rs2_data;
    logic [31:0] id_ex_imm;
    logic [4:0]  id_ex_rs1_addr;
    logic [4:0]  id_ex_rs2_addr;
    logic [4:0]  id_ex_rd_addr;
    logic [3:0]  id_ex_alu_op;
    logic        id_ex_m_ext;
    logic [2:0]  id_ex_m_op;
    logic        id_ex_alu_src;
    logic        id_ex_mem_read;
    logic        id_ex_mem_write;
    logic [2:0]  id_ex_mem_size;
    logic        id_ex_mem_unsigned;
    logic        id_ex_reg_write;
    logic [1:0]  id_ex_reg_src;
    logic        id_ex_branch;
    logic        id_ex_jump;
    logic        id_ex_ecall;
    logic        id_ex_ebreak;
    logic        id_ex_valid;
    logic        id_ex_pred_taken;
    logic [31:0] id_ex_pred_target;

    // EX stage signals
    logic [31:0] alu_result_ex;
    logic [31:0] branch_target_ex;
    logic        branch_taken_ex;
    logic [31:0] jump_target_ex;
    logic        jump_ex;
    logic        ex_busy;
    logic        ex_result_valid;
    logic [31:0] rs2_forwarded_ex;  // Forwarded rs2 for store instructions

    // BTB update signals from EX stage
    logic [31:0] btb_ex_pc;
    logic        btb_ex_is_branch;
    logic        btb_ex_taken;
    logic [31:0] btb_ex_target;
    logic        btb_ex_valid;
    logic        btb_pred_mismatch;  // Prediction mismatch (for flush)

    // EX/MEM pipeline registers
    logic [31:0] ex_mem_alu_result;
    logic [31:0] ex_mem_pc_plus_4;
    logic [31:0] ex_mem_rs2_data;
    logic [4:0]  ex_mem_rd_addr;
    logic        ex_mem_mem_read;
    logic        ex_mem_mem_write;
    logic [2:0]  ex_mem_mem_size;
    logic        ex_mem_mem_unsigned;
    logic        ex_mem_reg_write;
    logic [1:0]  ex_mem_reg_src;
    logic        ex_mem_valid;

    // MEM stage signals
    logic [31:0] mem_data_mem;
    logic        mem_data_valid;
    logic        mem_busy;

    // MEM/WB pipeline registers
    logic [31:0] mem_wb_alu_result;
    logic [31:0] mem_wb_mem_data;
    logic [31:0] mem_wb_pc_plus_4;
    logic [4:0]  mem_wb_rd_addr;
    logic        mem_wb_reg_write;
    logic [1:0]  mem_wb_reg_src;
    logic        mem_wb_valid;

    // WB stage signals
    logic [31:0] wb_data;

    // Hazard detection signals
    logic        stall_if;
    logic        stall_id;
    logic        flush_if;
    logic        flush_id;
    logic        flush_ex;

    // Forwarding signals
    logic [1:0]  forward_a;
    logic [1:0]  forward_b;
    logic        stall_mem_wb;
    logic        load_completing_stall_int;
    logic        load_completing_stall_r;
    logic [31:0] id_ex_fwd_data;
    logic [31:0] ex_mem_fwd_data;
    logic        jump_id_effective;

    // Performance counter internal signals
    logic        data_hazard_stall_int;

    // req/ack signals between if_stage and ICache/no-ICache bridge
    logic        if_i_req;
    logic [31:0] if_i_addr;
    logic [31:0] if_i_rdata;
    logic        if_i_ack;

    // req/ack signals between mem_stage and DCache (or bypass bridge)
    logic        mem_d_req;
    logic        mem_d_we;
    logic [31:0] mem_d_addr;
    logic [31:0] mem_d_wdata;
    logic [3:0]  mem_d_wstrb;
    logic [31:0] mem_d_rdata;
    logic        mem_d_ack;

    // ========================================================================
    // Debug outputs
    // ========================================================================

    assign debug_pc = if_id_pc;
    assign debug_inst = if_id_inst;
    // Early jump is suppressed while memory stalls freeze the pipeline,
    // or when a conditional branch in EX is taken (the instruction in ID
    // is on the wrong sequential path and must not redirect the PC).
    assign jump_id_effective = jump_id_early && !mem_busy && !ex_busy && !branch_taken_ex;

    // ========================================================================
    // Module instantiations
    // ========================================================================

    // IF stage
    if_stage #(
        .RESET_VECTOR(RESET_VECTOR)
    ) u_if_stage (
        .clk(clk),
        .rst_n(rst_n),
        .stall_if(stall_if || mem_busy || ex_busy),
        .stall_id(stall_id || mem_busy || ex_busy),
        .flush_if(flush_if),
        .branch_taken(branch_taken_ex),
        .branch_target(branch_target_ex),
        .jump(jump_id_effective),       // Early jump when ID can advance
        .jump_target(jump_target_id),    // Use ID stage jump target
        // BTB update signals from EX stage
        .btb_ex_pc(btb_ex_pc),
        .btb_ex_is_branch(btb_ex_is_branch),
        .btb_ex_taken(btb_ex_taken),
        .btb_ex_target(btb_ex_target),
        .btb_ex_valid(btb_ex_valid),
        // Outputs
        .i_req(if_i_req),
        .i_addr(if_i_addr),
        .i_rdata(if_i_rdata),
        .i_ack(if_i_ack),
        .pc_if(pc_if),
        .pc_plus_4_if(pc_plus_4_if),
        .instruction_if(instruction_if),
        .if_valid(if_valid),
        .if_pred_taken(if_pred_taken),
        .if_pred_target(if_pred_target),
        .inst_addr_misaligned(inst_addr_misaligned)
    );

    // IF/ID pipeline registers
    if_id_regs u_if_id_regs (
        .clk(clk),
        .rst_n(rst_n),
        .stall_id(stall_id || mem_busy || ex_busy),
        .flush_if(flush_if),
        .pc_if(pc_if),
        .pc_plus_4_if(pc_plus_4_if),
        .instruction_if(instruction_if),
        .if_valid(if_valid),
        .if_pred_taken(if_pred_taken),
        .if_pred_target(if_pred_target),
        .if_id_pc(if_id_pc),
        .if_id_pc_plus_4(if_id_pc_plus_4),
        .if_id_inst(if_id_inst),
        .if_id_valid(if_id_valid),
        .if_id_pred_taken(if_id_pred_taken),
        .if_id_pred_target(if_id_pred_target)
    );

    // Register file
    assign id_ex_fwd_data = (id_ex_reg_src == 2'b10) ? id_ex_pc_plus_4 : alu_result_ex;
    assign ex_mem_fwd_data = (ex_mem_reg_src == 2'b10) ? ex_mem_pc_plus_4 : ex_mem_alu_result;

    register_file u_register_file (
        .clk(clk),
        .rst_n(rst_n),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data),
        .rd_addr(mem_wb_rd_addr),
        .rd_data(wb_data),
        .reg_write(mem_wb_reg_write && mem_wb_valid),
        // ID/EX stage forwarding (EX stage result, highest priority)
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_rd_data(id_ex_fwd_data),
        .id_ex_reg_write(id_ex_reg_write && id_ex_valid && !id_ex_mem_read),
        // EX/MEM stage forwarding (for non-load instructions)
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_rd_data(ex_mem_fwd_data),
        .ex_mem_reg_write(ex_mem_reg_write && ex_mem_valid && !ex_mem_mem_read)
    );

    // ID stage
    id_stage u_id_stage (
        .inst(if_id_inst),
        .pc(if_id_pc),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr(rd_addr_id),
        .rs1_data(rs1_data),         // For early jump calculation
        .imm(imm_id),
        .alu_op(alu_op_id),
        .m_ext(m_ext_id),
        .m_op(m_op_id),
        .alu_src(alu_src_id),
        .mem_read(mem_read_id),
        .mem_write(mem_write_id),
        .mem_size(mem_size_id),
        .mem_unsigned(mem_unsigned_id),
        .reg_write(reg_write_id),
        .reg_src(reg_src_id),
        .branch(branch_id),
        .jump(jump_id),
        .ecall(ecall_id),
        .ebreak(ebreak_id),
        .jump_id(jump_id_early),     // Early jump signal
        .jump_target_id(jump_target_id), // Early jump target
        .jalr_id(jalr_id_early),     // JALR indicator
        .illegal_inst(illegal_inst),
        .id_valid(if_id_valid)
    );

    // ID/EX pipeline registers
    id_ex_regs u_id_ex_regs (
        .clk(clk),
        .rst_n(rst_n),
        .stall_id(stall_id || mem_busy || ex_busy),
        .flush_id(flush_id),
        .flush_ex(flush_ex),
        .if_id_pc(if_id_pc),
        .if_id_pc_plus_4(if_id_pc_plus_4),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data),
        .imm_id(imm_id),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr_id(rd_addr_id),
        .alu_op_id(alu_op_id),
        .m_ext_id(m_ext_id),
        .m_op_id(m_op_id),
        .alu_src_id(alu_src_id),
        .mem_read_id(mem_read_id),
        .mem_write_id(mem_write_id),
        .mem_size_id(mem_size_id),
        .mem_unsigned_id(mem_unsigned_id),
        .reg_write_id(reg_write_id),
        .reg_src_id(reg_src_id),
        .branch_id(branch_id),
        .jump_id(jump_id),
        .ecall_id(ecall_id),
        .ebreak_id(ebreak_id),
        .if_id_valid(if_id_valid),
        .if_id_pred_taken(if_id_pred_taken),
        .if_id_pred_target(if_id_pred_target),
        .id_ex_pc(id_ex_pc),
        .id_ex_pc_plus_4(id_ex_pc_plus_4),
        .id_ex_rs1_data(id_ex_rs1_data),
        .id_ex_rs2_data(id_ex_rs2_data),
        .id_ex_imm(id_ex_imm),
        .id_ex_rs1_addr(id_ex_rs1_addr),
        .id_ex_rs2_addr(id_ex_rs2_addr),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_alu_op(id_ex_alu_op),
        .id_ex_m_ext(id_ex_m_ext),
        .id_ex_m_op(id_ex_m_op),
        .id_ex_alu_src(id_ex_alu_src),
        .id_ex_mem_read(id_ex_mem_read),
        .id_ex_mem_write(id_ex_mem_write),
        .id_ex_mem_size(id_ex_mem_size),
        .id_ex_mem_unsigned(id_ex_mem_unsigned),
        .id_ex_reg_write(id_ex_reg_write),
        .id_ex_reg_src(id_ex_reg_src),
        .id_ex_branch(id_ex_branch),
        .id_ex_jump(id_ex_jump),
        .id_ex_ecall(id_ex_ecall),
        .id_ex_ebreak(id_ex_ebreak),
        .id_ex_valid(id_ex_valid),
        .id_ex_pred_taken(id_ex_pred_taken),
        .id_ex_pred_target(id_ex_pred_target)
    );

    // EX stage
    ex_stage #(
        .ENABLE_FORWARDING(ENABLE_FORWARDING)
    ) u_ex_stage (
        .clk(clk),
        .rst_n(rst_n),
        .id_ex_pc(id_ex_pc),
        .id_ex_rs1_data(id_ex_rs1_data),
        .id_ex_rs2_data(id_ex_rs2_data),
        .id_ex_imm(id_ex_imm),
        .id_ex_alu_op(id_ex_alu_op),
        .id_ex_m_ext(id_ex_m_ext),
        .id_ex_m_op(id_ex_m_op),
        .id_ex_alu_src(id_ex_alu_src),
        .id_ex_branch(id_ex_branch),
        .id_ex_jump(id_ex_jump),
        .id_ex_valid(id_ex_valid),
        // BTB prediction signals
        .if_pred_taken(id_ex_pred_taken),
        .if_pred_target(id_ex_pred_target),
        .forward_a(forward_a),
        .forward_b(forward_b),
        .ex_mem_alu_result(ex_mem_alu_result),
        .wb_data(wb_data),
        // Outputs
        .alu_result(alu_result_ex),
        .rs2_forwarded_ex(rs2_forwarded_ex),
        .branch_target(branch_target_ex),
        .branch_taken(branch_taken_ex),
        .jump_target(jump_target_ex),
        .jump(jump_ex),
        .ex_busy(ex_busy),
        .ex_result_valid(ex_result_valid),
        // BTB update outputs
        .btb_ex_pc(btb_ex_pc),
        .btb_ex_is_branch(btb_ex_is_branch),
        .btb_ex_taken(btb_ex_taken),
        .btb_ex_target(btb_ex_target),
        .btb_ex_valid(btb_ex_valid),
        .btb_pred_mismatch(btb_pred_mismatch)
    );

    // Exception signals from EX stage
    assign ecall_exception = id_ex_ecall && id_ex_valid;
    assign ebreak_exception = id_ex_ebreak && id_ex_valid;

    // EX/MEM pipeline registers
    ex_mem_regs u_ex_mem_regs (
        .clk(clk),
        .rst_n(rst_n),
        .stall_mem(mem_busy),
        .alu_result_ex(alu_result_ex),
        .id_ex_pc_plus_4(id_ex_pc_plus_4),
        .rs2_forwarded_ex(rs2_forwarded_ex),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_mem_read(id_ex_mem_read),
        .id_ex_mem_write(id_ex_mem_write),
        .id_ex_mem_size(id_ex_mem_size),
        .id_ex_mem_unsigned(id_ex_mem_unsigned),
        .id_ex_reg_write(id_ex_reg_write),
        .id_ex_reg_src(id_ex_reg_src),
        .id_ex_valid(ex_result_valid),
        .ex_mem_alu_result(ex_mem_alu_result),
        .ex_mem_pc_plus_4(ex_mem_pc_plus_4),
        .ex_mem_rs2_data(ex_mem_rs2_data),
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_mem_read(ex_mem_mem_read),
        .ex_mem_mem_write(ex_mem_mem_write),
        .ex_mem_mem_size(ex_mem_mem_size),
        .ex_mem_mem_unsigned(ex_mem_mem_unsigned),
        .ex_mem_reg_write(ex_mem_reg_write),
        .ex_mem_reg_src(ex_mem_reg_src),
        .ex_mem_valid(ex_mem_valid)
    );

    // MEM stage
    mem_stage #(
        .ENABLE_MISALIGN_TRAP(ENABLE_MISALIGN_TRAP)
    ) u_mem_stage (
        .clk(clk),
        .rst_n(rst_n),
        .ex_mem_alu_result(ex_mem_alu_result),
        .ex_mem_rs2_data(ex_mem_rs2_data),
        .ex_mem_mem_read(ex_mem_mem_read),
        .ex_mem_mem_write(ex_mem_mem_write),
        .ex_mem_mem_size(ex_mem_mem_size),
        .ex_mem_mem_unsigned(ex_mem_mem_unsigned),
        .ex_mem_valid(ex_mem_valid),
        .d_req  (mem_d_req),
        .d_we   (mem_d_we),
        .d_addr (mem_d_addr),
        .d_wdata(mem_d_wdata),
        .d_wstrb(mem_d_wstrb),
        .d_rdata(mem_d_rdata),
        .d_ack  (mem_d_ack),
        .mem_data(mem_data_mem),
        .mem_data_valid(mem_data_valid),
        .mem_busy(mem_busy),
        .load_addr_misaligned(load_addr_misaligned),
        .store_addr_misaligned(store_addr_misaligned)
    );

    // MEM/WB stall conditions:
    //   1. mem_busy: any DCache miss (load or store). EX/MEM is frozen while
    //      mem_busy is high; if MEM/WB is not also frozen it will re-capture the
    //      same EX/MEM values every cycle, causing wb_inst_commit to fire
    //      repeatedly for the same instruction and inflating inst_counter.
    //   2. load_completing_stall_r: one-cycle extra hold after a load completes
    //      when the loaded value is needed for forwarding (see below).
    //
    // When a load completes and a dependent instruction is in ID stage,
    // load_completing_stall (in hazard unit) stalls IF/ID for one cycle.
    // However, MEM/WB advances at the same cycle (capturing loaded data),
    // and then advances AGAIN the next cycle (before the dependent SW reaches EX),
    // losing the loaded value before forwarding can occur.
    //
    // Fix: stall MEM/WB for one extra cycle after load_completing_stall fires,
    // keeping the loaded value available in MEM/WB when the dependent instruction
    // enters EX and forwarding is needed.
    assign load_completing_stall_int =
        ex_mem_mem_read && !mem_busy && (ex_mem_rd_addr != 5'h0) &&
        ((ex_mem_rd_addr == rs1_addr) || (ex_mem_rd_addr == rs2_addr));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            load_completing_stall_r <= 1'b0;
        else
            load_completing_stall_r <= load_completing_stall_int;
    end

    assign stall_mem_wb = mem_busy || load_completing_stall_r;

    // MEM/WB pipeline registers
    mem_wb_regs u_mem_wb_regs (
        .clk(clk),
        .rst_n(rst_n),
        .stall_mem(stall_mem_wb),
        .ex_mem_alu_result(ex_mem_alu_result),
        .mem_data_mem(mem_data_mem),
        .id_ex_pc_plus_4(ex_mem_pc_plus_4),
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_reg_write(ex_mem_reg_write),
        .ex_mem_reg_src(ex_mem_reg_src),
        .ex_mem_valid(ex_mem_valid),
        .mem_wb_alu_result(mem_wb_alu_result),
        .mem_wb_mem_data(mem_wb_mem_data),
        .mem_wb_pc_plus_4(mem_wb_pc_plus_4),
        .mem_wb_rd_addr(mem_wb_rd_addr),
        .mem_wb_reg_write(mem_wb_reg_write),
        .mem_wb_reg_src(mem_wb_reg_src),
        .mem_wb_valid(mem_wb_valid)
    );

    // WB stage
    wb_stage u_wb_stage (
        .mem_wb_alu_result(mem_wb_alu_result),
        .mem_wb_mem_data(mem_wb_mem_data),
        .mem_wb_pc_plus_4(mem_wb_pc_plus_4),
        .mem_wb_reg_src(mem_wb_reg_src),
        .wb_data(wb_data)
    );

    // Hazard detection unit
    hazard_detection_unit u_hazard (
        .id_rs1_addr(rs1_addr),
        .id_rs2_addr(rs2_addr),
        .jump_id(jump_id_effective),
        .jalr_id(jalr_id_early),
        .jump_target_id(jump_target_id),
        .if_id_pc(if_id_pc),
        .id_ex_rd_addr(id_ex_rd_addr),
        .id_ex_mem_read(id_ex_mem_read),
        .id_ex_reg_write(id_ex_reg_write),
        .mem_busy(mem_busy),              // Changed from id_ex_valid
        .ex_mem_rd_addr(ex_mem_rd_addr),
        .ex_mem_mem_read(ex_mem_mem_read),
        .ex_mem_reg_write(ex_mem_reg_write),
        .branch_taken(branch_taken_ex),
        .jump(jump_ex),
        .btb_pred_mismatch(btb_pred_mismatch),  // BTB prediction mismatch
        .stall_if(stall_if),
        .stall_id(stall_id),
        .flush_if(flush_if),
        .flush_id(flush_id),
        .flush_ex(flush_ex),
        .data_hazard_stall(data_hazard_stall_int)
    );

    // Forwarding unit
    generate
        if (ENABLE_FORWARDING) begin : gen_forwarding
            forwarding_unit u_forwarding (
                .id_ex_rs1_addr(id_ex_rs1_addr),
                .id_ex_rs2_addr(id_ex_rs2_addr),
                .ex_mem_rd_addr(ex_mem_rd_addr),
                .ex_mem_reg_write(ex_mem_reg_write),
                .ex_mem_mem_read(ex_mem_mem_read),
                .mem_wb_rd_addr(mem_wb_rd_addr),
                .mem_wb_reg_write(mem_wb_reg_write),
                .forward_a(forward_a),
                .forward_b(forward_b)
            );
        end else begin : gen_no_forwarding
            assign forward_a = 2'b00;
            assign forward_b = 2'b00;
        end
    endgenerate

    // Performance counter: committed instruction signal
    // Gate with !stall_mem_wb: when MEM/WB register is frozen the same instruction
    // stays in WB for multiple cycles; only count it when the stage actually advances.
    assign wb_inst_commit    = mem_wb_valid && !stall_mem_wb;
    assign perf_icache_stall = if_i_req && !if_i_ack;
    assign perf_dcache_stall = mem_busy;
    assign perf_data_stall   = data_hazard_stall_int;
    assign perf_ctrl_flush   = flush_if;
    assign perf_muldiv_stall = ex_busy;
    assign perf_branch       = id_ex_branch && ex_result_valid;
    assign perf_btb_miss     = btb_pred_mismatch;

    // ========================================================================
    // ICache: between if_stage and external i_axi_* port
    // ========================================================================
    generate
        if (ENABLE_ICACHE) begin : gen_icache
            icache #(
                .CACHE_SIZE(ICACHE_SIZE),
                .WAYS(CACHE_WAYS),
                .LINE_SIZE(CACHE_LINE)
            ) u_icache (
                .clk(clk),
                .rst_n(rst_n),
                .flush(flush_if),
                .cpu_req (if_i_req),
                .cpu_addr(if_i_addr),
                .cpu_rdata(if_i_rdata),
                .cpu_ack (if_i_ack),
                .mem_araddr (i_axi_araddr),
                .mem_arprot (i_axi_arprot),
                .mem_arvalid(i_axi_arvalid),
                .mem_arready(i_axi_arready),
                .mem_rdata  (i_axi_rdata),
                .mem_rresp  (i_axi_rresp),
                .mem_rvalid (i_axi_rvalid),
                .mem_rready (i_axi_rready)
            );
        end else begin : gen_no_icache
            // req/ack -> AXI4-Lite bridge (no-cache bypass)
            localparam logic [1:0] IBR_IDLE  = 2'd0;
            localparam logic [1:0] IBR_RADDR = 2'd1;
            localparam logic [1:0] IBR_RDATA = 2'd2;

            logic [1:0]  i_br_state;
            logic [31:0] i_addr_hold;

            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    i_br_state <= IBR_IDLE;
                    i_addr_hold <= '0;
                end else begin
                    case (i_br_state)
                        IBR_IDLE: begin
                            if (if_i_req) begin
                                i_addr_hold <= if_i_addr;
                                if (i_axi_arready)
                                    i_br_state <= IBR_RDATA;
                                else
                                    i_br_state <= IBR_RADDR;
                            end
                        end
                        IBR_RADDR: begin
                            if (i_axi_arready)
                                i_br_state <= IBR_RDATA;
                        end
                        IBR_RDATA: begin
                            if (i_axi_rvalid)
                                i_br_state <= IBR_IDLE;
                        end
                        default: i_br_state <= IBR_IDLE;
                    endcase
                end
            end

            // 8-byte aligned address for 64-bit bus
            assign i_axi_araddr  = (i_br_state == IBR_IDLE)
                                   ? {if_i_addr[31:3], 3'b000}
                                   : {i_addr_hold[31:3], 3'b000};
            assign i_axi_arprot  = 3'b000;
            assign i_axi_arvalid = (i_br_state == IBR_RADDR) ||
                                   ((i_br_state == IBR_IDLE) && if_i_req);
            assign i_axi_rready  = (i_br_state == IBR_RDATA);

            // Select correct 32-bit word from 64-bit response
            assign if_i_rdata = i_addr_hold[2] ? i_axi_rdata[63:32]
                                               : i_axi_rdata[31:0];
            assign if_i_ack   = (i_br_state == IBR_RDATA) && i_axi_rvalid;
        end
    endgenerate

    // ========================================================================
    // DCache: between mem_stage and external d_axi_* port
    // ========================================================================
    generate
        if (ENABLE_DCACHE) begin : gen_dcache
            // ----------------------------------------------------------------
            // MMIO detection: 0x60xx_xxxx (UART/Timer) bypasses the DCache.
            // mem_d_addr is held stable by mem_stage for the whole transaction.
            // ----------------------------------------------------------------
            logic mmio_sel;
            assign mmio_sel = (mem_d_addr[31:24] == 8'h60);

            // ----------------------------------------------------------------
            // MMIO bypass bridge: state machine + AXI driver signals
            // ----------------------------------------------------------------
            localparam logic [2:0] BP_IDLE  = 3'd0;
            localparam logic [2:0] BP_RADDR = 3'd1;
            localparam logic [2:0] BP_RDATA = 3'd2;
            localparam logic [2:0] BP_WADDR = 3'd3;
            localparam logic [2:0] BP_WDATA = 3'd4;
            localparam logic [2:0] BP_WRESP = 3'd5;

            logic [2:0]  bp_state;
            logic [31:0] bp_addr_hold;

            // Gated AXI inputs to the bypass bridge
            logic bp_arready_w, bp_rvalid_w, bp_awready_w, bp_wready_w, bp_bvalid_w;
            assign bp_arready_w = mmio_sel ? d_axi_arready : 1'b0;
            assign bp_rvalid_w  = mmio_sel ? d_axi_rvalid  : 1'b0;
            assign bp_awready_w = mmio_sel ? d_axi_awready : 1'b0;
            assign bp_wready_w  = mmio_sel ? d_axi_wready  : 1'b0;
            assign bp_bvalid_w  = mmio_sel ? d_axi_bvalid  : 1'b0;

            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    bp_state     <= BP_IDLE;
                    bp_addr_hold <= '0;
                end else case (bp_state)
                    BP_IDLE: begin
                        if (mem_d_req && mmio_sel) begin
                            bp_addr_hold <= mem_d_addr;
                            bp_state     <= mem_d_we ? BP_WADDR : BP_RADDR;
                        end
                    end
                    BP_RADDR: if (bp_arready_w) bp_state <= BP_RDATA;
                    BP_RDATA: if (bp_rvalid_w)  bp_state <= BP_IDLE;
                    BP_WADDR: if (bp_awready_w) bp_state <= BP_WDATA;
                    BP_WDATA: if (bp_wready_w)  bp_state <= BP_WRESP;
                    BP_WRESP: if (bp_bvalid_w)  bp_state <= BP_IDLE;
                    default:  bp_state <= BP_IDLE;
                endcase
            end

            // Bypass bridge AXI outputs (exact address, data in [31:0])
            logic [31:0] bp_araddr_o, bp_awaddr_o;
            logic [63:0] bp_wdata_o;
            logic [7:0]  bp_wstrb_o;
            logic        bp_arvalid_o, bp_rready_o;
            logic        bp_awvalid_o, bp_wvalid_o, bp_bready_o;
            logic        bp_ack;
            logic [31:0] bp_rdata_o;

            assign bp_araddr_o  = bp_addr_hold;
            assign bp_arvalid_o = (bp_state == BP_RADDR);
            assign bp_rready_o  = (bp_state == BP_RDATA);
            assign bp_awaddr_o  = bp_addr_hold;
            assign bp_awvalid_o = (bp_state == BP_WADDR);
            assign bp_wdata_o   = {32'h0, mem_d_wdata};
            assign bp_wstrb_o   = {4'h0,  mem_d_wstrb};
            assign bp_wvalid_o  = (bp_state == BP_WDATA);
            assign bp_bready_o  = (bp_state == BP_WRESP);
            assign bp_ack       = (bp_state == BP_RDATA && bp_rvalid_w) ||
                                  (bp_state == BP_WRESP && bp_bvalid_w);
            assign bp_rdata_o   = d_axi_rdata[31:0];  // MMIO response in [31:0]

            // ----------------------------------------------------------------
            // DCache intermediate AXI signals
            // ----------------------------------------------------------------
            logic [31:0] dc_araddr_o, dc_awaddr_o;
            logic [2:0]  dc_arprot_o, dc_awprot_o;
            logic        dc_arvalid_o, dc_rready_o;
            logic        dc_awvalid_o, dc_wvalid_o, dc_bready_o;
            logic [127:0] dc_wdata_o;
            logic [15:0]  dc_wstrb_o;
            logic        dc_ack;
            logic [31:0] dc_rdata_o;

            // Gated AXI inputs to the DCache
            logic        dc_arready_w, dc_rvalid_w, dc_awready_w;
            logic        dc_wready_w,  dc_bvalid_w;
            logic [127:0] dc_rdata_w;
            logic [1:0]  dc_rresp_w, dc_bresp_w;

            assign dc_arready_w = mmio_sel ? 1'b0 : d_axi_arready;
            assign dc_rdata_w   = d_axi_rdata;
            assign dc_rresp_w   = d_axi_rresp;
            assign dc_rvalid_w  = mmio_sel ? 1'b0 : d_axi_rvalid;
            assign dc_awready_w = mmio_sel ? 1'b0 : d_axi_awready;
            assign dc_wready_w  = mmio_sel ? 1'b0 : d_axi_wready;
            assign dc_bresp_w   = d_axi_bresp;
            assign dc_bvalid_w  = mmio_sel ? 1'b0 : d_axi_bvalid;

            dcache #(
                .CACHE_SIZE(DCACHE_SIZE),
                .WAYS(DCACHE_WAYS),
                .LINE_SIZE(DCACHE_LINE)
            ) u_dcache (
                .clk      (clk),
                .rst_n    (rst_n),
                // CPU-side: only non-MMIO requests reach the cache
                .cpu_req  (mem_d_req && !mmio_sel),
                .cpu_we   (mem_d_we),
                .cpu_addr (mem_d_addr),
                .cpu_wdata(mem_d_wdata),
                .cpu_wstrb(mem_d_wstrb),
                .cpu_rdata(dc_rdata_o),
                .cpu_ack  (dc_ack),
                // Memory-side AXI4-Lite (64-bit)
                .mem_araddr (dc_araddr_o),
                .mem_arprot (dc_arprot_o),
                .mem_arvalid(dc_arvalid_o),
                .mem_arready(dc_arready_w),
                .mem_rdata  (dc_rdata_w),
                .mem_rresp  (dc_rresp_w),
                .mem_rvalid (dc_rvalid_w),
                .mem_rready (dc_rready_o),
                .mem_awaddr (dc_awaddr_o),
                .mem_awprot (dc_awprot_o),
                .mem_awvalid(dc_awvalid_o),
                .mem_awready(dc_awready_w),
                .mem_wdata  (dc_wdata_o),
                .mem_wstrb  (dc_wstrb_o),
                .mem_wvalid (dc_wvalid_o),
                .mem_wready (dc_wready_w),
                .mem_bresp  (dc_bresp_w),
                .mem_bvalid (dc_bvalid_w),
                .mem_bready (dc_bready_o)
            );

            // ----------------------------------------------------------------
            // AXI mux: MMIO bypass vs DCache
            // mmio_sel is stable for the duration of a transaction.
            // ----------------------------------------------------------------
            assign d_axi_araddr   = mmio_sel ? bp_araddr_o  : dc_araddr_o;
            assign d_axi_arprot   = mmio_sel ? 3'b000       : dc_arprot_o;
            assign d_axi_arvalid  = mmio_sel ? bp_arvalid_o : dc_arvalid_o;
            assign d_axi_rready   = mmio_sel ? bp_rready_o  : dc_rready_o;

            assign d_axi_awaddr   = mmio_sel ? bp_awaddr_o  : dc_awaddr_o;
            assign d_axi_awprot   = mmio_sel ? 3'b000       : dc_awprot_o;
            assign d_axi_awvalid  = mmio_sel ? bp_awvalid_o : dc_awvalid_o;
            assign d_axi_wdata    = mmio_sel ? bp_wdata_o   : dc_wdata_o;
            assign d_axi_wstrb    = mmio_sel ? bp_wstrb_o   : dc_wstrb_o;
            assign d_axi_wvalid   = mmio_sel ? bp_wvalid_o  : dc_wvalid_o;
            assign d_axi_bready   = mmio_sel ? bp_bready_o  : dc_bready_o;

            // CPU interface: route from bypass bridge or DCache
            assign mem_d_ack   = mmio_sel ? bp_ack     : dc_ack;
            assign mem_d_rdata = mmio_sel ? bp_rdata_o : dc_rdata_o;

        end else begin : gen_no_dcache
            // req/ack → AXI4-Lite bridge (no-cache bypass).
            // For MMIO (0x60xx_xxxx): exact address, read data from [31:0].
            // For memory:             8-byte aligned addr, word selected by addr[2].
            localparam logic [2:0] BR_IDLE  = 3'd0;
            localparam logic [2:0] BR_RADDR = 3'd1;
            localparam logic [2:0] BR_RDATA = 3'd2;
            localparam logic [2:0] BR_WADDR = 3'd3;
            localparam logic [2:0] BR_WDATA = 3'd4;
            localparam logic [2:0] BR_WRESP = 3'd5;

            logic [2:0]  br_state;
            logic [31:0] br_addr;   // latched address for the active transaction
            logic        br_mmio;   // latched MMIO flag

            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    br_state <= BR_IDLE;
                    br_addr  <= '0;
                    br_mmio  <= 1'b0;
                end else case (br_state)
                    BR_IDLE: begin
                        if (mem_d_req) begin
                            br_addr  <= mem_d_addr;
                            br_mmio  <= (mem_d_addr[31:24] == 8'h60);
                            br_state <= mem_d_we ? BR_WADDR : BR_RADDR;
                        end
                    end
                    BR_RADDR: if (d_axi_arready) br_state <= BR_RDATA;
                    BR_RDATA: if (d_axi_rvalid)  br_state <= BR_IDLE;
                    BR_WADDR: if (d_axi_awready) br_state <= BR_WDATA;
                    BR_WDATA: if (d_axi_wready)  br_state <= BR_WRESP;
                    BR_WRESP: if (d_axi_bvalid)  br_state <= BR_IDLE;
                    default:  br_state <= BR_IDLE;
                endcase
            end

            // Read address: MMIO keeps exact addr; memory uses 8-byte alignment
            assign d_axi_araddr  = br_mmio ? br_addr : {br_addr[31:3], 3'b000};
            assign d_axi_arprot  = 3'b000;
            assign d_axi_arvalid = (br_state == BR_RADDR);
            assign d_axi_rready  = (br_state == BR_RDATA);

            // Write address: same rule as read
            assign d_axi_awaddr  = br_mmio ? br_addr : {br_addr[31:3], 3'b000};
            assign d_axi_awprot  = 3'b000;
            assign d_axi_awvalid = (br_state == BR_WADDR);

            // Write data: MMIO puts 32-bit word in [31:0]; memory uses addr[2] lane
            assign d_axi_wdata   = (br_mmio || !br_addr[2])
                                   ? {32'h0, mem_d_wdata}
                                   : {mem_d_wdata, 32'h0};
            assign d_axi_wstrb   = (br_mmio || !br_addr[2])
                                   ? {4'h0, mem_d_wstrb}
                                   : {mem_d_wstrb, 4'h0};
            assign d_axi_wvalid  = (br_state == BR_WDATA);
            assign d_axi_bready  = (br_state == BR_WRESP);

            // Read data: MMIO always [31:0]; memory selects by addr[2]
            assign mem_d_rdata = (!br_mmio && br_addr[2])
                                 ? d_axi_rdata[63:32]
                                 : d_axi_rdata[31:0];
            assign mem_d_ack   = (br_state == BR_RDATA && d_axi_rvalid) ||
                                 (br_state == BR_WRESP && d_axi_bvalid);
        end
    endgenerate

endmodule
