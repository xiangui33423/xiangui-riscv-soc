// ============================================================================
// Hazard Detection Unit
// ============================================================================
// Description: Detects pipeline hazards and generates stall/flush signals
//              - Data hazard: stall pipeline when register is written and read
//              - Control hazard: flush pipeline on branch/jump
// ============================================================================

module hazard_detection_unit (
    // Inputs from ID stage
    input  logic [4:0]  id_rs1_addr,
    input  logic [4:0]  id_rs2_addr,
    input  logic        jump_id,         // Early jump from ID stage
    input  logic        jalr_id,         // JALR instruction in ID stage
    input  logic [31:0] jump_target_id,  // Jump target from ID stage
    input  logic [31:0] if_id_pc,        // PC in IF/ID registers

    // Inputs from ID/EX stage
    input  logic [4:0]  id_ex_rd_addr,
    input  logic        id_ex_mem_read,
    input  logic        id_ex_reg_write,
    input  logic        mem_busy,        // MEM stage busy (AXI transaction in progress)

    // Inputs from EX/MEM stage
    input  logic [4:0]  ex_mem_rd_addr,
    input  logic        ex_mem_mem_read,
    input  logic        ex_mem_reg_write,

    // Inputs from EX stage
    input  logic        branch_taken,
    input  logic        jump,
    input  logic        btb_pred_mismatch,  // BTB prediction was wrong

    // Control outputs
    output logic        stall_if,
    output logic        stall_id,
    output logic        flush_if,
    output logic        flush_id,
    output logic        flush_ex,

    // Performance counter output
    output logic        data_hazard_stall  // high when pipeline stalls due to data hazard
);

    // ========================================================================
    // Load-use hazard detection
    // ========================================================================
    // If the instruction in EX stage is a LOAD, and the destination register
    // is used by the instruction in ID stage, we need to stall for one cycle
    // because the load data is not available until MEM stage
    //
    // Special case: JALR in ID stage depends on load in EX or MEM stage
    // We need to stall until the load data is available in WB stage

    logic load_use_hazard;
    logic jalr_data_hazard;
    logic jalr_hazard_from_id_ex;
    logic load_completing_stall;  // Load completing when AXI transaction finishes

    always_comb begin
        load_use_hazard = 1'b0;
        jalr_data_hazard = 1'b0;
        jalr_hazard_from_id_ex = 1'b0;
        load_completing_stall = 1'b0;

        // Standard load-use hazard
        if (id_ex_mem_read && (id_ex_rd_addr != 5'h0)) begin
            if ((id_ex_rd_addr == id_rs1_addr) || (id_ex_rd_addr == id_rs2_addr)) begin
                load_use_hazard = 1'b1;
            end
        end

        // Load completing in EX/MEM stage when AXI transaction finishes (mem_busy drops to 0).
        // At this moment, the load data becomes available in MEM/WB at the next posedge,
        // but the instruction in IF/ID (which will advance to ID/EX) might depend on it.
        // We need to stall for one cycle WITHOUT flushing ID/EX (to preserve any non-dependent
        // instruction already there, like 'lui' in the 1-gap case: lbu → lui → andi).
        if (ex_mem_mem_read && !mem_busy && (ex_mem_rd_addr != 5'h0)) begin
            if ((ex_mem_rd_addr == id_rs1_addr) || (ex_mem_rd_addr == id_rs2_addr)) begin
                load_completing_stall = 1'b1;
            end
        end

        // JALR data hazard: JALR in ID stage needs rs1 value
        // If rs1 is being written by a load in EX stage, stall
        if (jalr_id && id_ex_mem_read && (id_ex_rd_addr != 5'h0) && (id_ex_rd_addr == id_rs1_addr)) begin
            jalr_data_hazard = 1'b1;
        end

        // JALR data hazard: JALR in ID stage needs rs1 value
        // If rs1 is being written by a load in MEM stage, stall
        if (jalr_id && ex_mem_mem_read && (ex_mem_rd_addr != 5'h0) && (ex_mem_rd_addr == id_rs1_addr)) begin
            jalr_data_hazard = 1'b1;
        end

        // JALR data hazard: JALR in ID stage needs rs1 value
        // If rs1 is being written by any instruction in EX stage (not just load), stall
        // This is conservative but ensures correctness
        if (jalr_id && id_ex_reg_write && (id_ex_rd_addr != 5'h0) && (id_ex_rd_addr == id_rs1_addr)) begin
            jalr_data_hazard = 1'b1;
            jalr_hazard_from_id_ex = 1'b1;
        end

        // JALR data hazard: JALR in ID stage needs rs1 value
        // If rs1 is being written by any instruction in MEM stage, stall
        if (jalr_id && ex_mem_reg_write && (ex_mem_rd_addr != 5'h0) && (ex_mem_rd_addr == id_rs1_addr)) begin
            jalr_data_hazard = 1'b1;
        end
    end

    // ========================================================================
    // Control hazard detection
    // ========================================================================
    // On ID-stage jump, only flush IF stage (ID stage instruction needs to complete)

    logic control_hazard_ex;  // Control hazard from EX stage
    logic control_hazard_id;  // Control hazard from ID stage

    assign control_hazard_ex = branch_taken || jump || btb_pred_mismatch;
    assign control_hazard_id = jump_id;

    // ========================================================================
    // Generate control signals
    // ========================================================================

    always_comb begin
        // Default: no stall, no flush
        stall_if = 1'b0;
        stall_id = 1'b0;
        flush_if = 1'b0;
        flush_id = 1'b0;
        flush_ex = 1'b0;

        // Load-use hazard: stall IF/ID and insert one bubble into EX.
        if (load_use_hazard) begin
            stall_if = 1'b1;
            stall_id = 1'b1;
            // Only flush EX when mem_busy=0 (EX/MEM is free to accept LW).
            // When mem_busy=1, EX/MEM is stalled so LW cannot advance anyway;
            // flushing ID/EX would destroy the LW instruction. Keep it in place.
            if (!mem_busy) begin
                flush_ex = 1'b1;
            end
        end

        // Load completing stall: AXI transaction finished, load data will be in MEM/WB next cycle.
        // Stall IF/ID to prevent dependent instruction from advancing with stale register data.
        // DO NOT flush EX - preserve any non-dependent instruction already in ID/EX pipeline stage.
        if (load_completing_stall) begin
            stall_if = 1'b1;
            stall_id = 1'b1;
            // NO flush_ex - just freeze, preserve non-dependent instructions in ID/EX
        end

        // JALR data hazard: stall IF/ID, but do NOT flush EX.
        // If hazard source is in ID/EX, we must insert one bubble into EX so the
        // producer can advance; otherwise ID/EX would be held forever and deadlock.
        if (jalr_data_hazard) begin
            stall_if = 1'b1;
            stall_id = 1'b1;
            if (jalr_hazard_from_id_ex && !mem_busy) begin
                flush_ex = 1'b1;
            end
        end

        // Control hazard from EX stage (branch/jump): flush IF and ID stages
        // 注意：如果 ID 阶段有跳转，优先处理 ID 的跳转，忽略 EX 的跳转
        // 因为 ID 的早期跳转已经处理了控制流，EX 的跳转是旧指令的残留信号
        if (control_hazard_ex && !jalr_data_hazard && !control_hazard_id) begin
            flush_if = 1'b1;
            flush_id = 1'b1;
        end

        // ID 阶段的控制冒险（早期跳转）：只 flush IF
        // 需要清掉顺序路径上的错误取指，同时保留 ID 阶段当前跳转指令。
        if (control_hazard_id && !jalr_data_hazard && !control_hazard_ex) begin
            flush_if = 1'b1;
        end
    end

    // Performance counter: any data hazard is stalling the pipeline
    assign data_hazard_stall = load_use_hazard || load_completing_stall || jalr_data_hazard;

endmodule
