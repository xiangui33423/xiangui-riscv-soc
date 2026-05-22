// ============================================================================
// IF/ID Pipeline Registers
// ============================================================================
// Description: Pipeline registers between Instruction Fetch and Decode stages
// ============================================================================

module if_id_regs (
    input  logic        clk,
    input  logic        rst_n,

    // Control signals
    input  logic        stall_id,
    input  logic        flush_if,

    // Inputs from IF stage
    input  logic [31:0] pc_if,
    input  logic [31:0] pc_plus_4_if,
    input  logic [31:0] instruction_if,
    input  logic        if_valid,
    input  logic        if_pred_taken,     // BTB prediction result
    input  logic [31:0] if_pred_target,    // BTB predicted target

    // Outputs to ID stage
    output logic [31:0] if_id_pc,
    output logic [31:0] if_id_pc_plus_4,
    output logic [31:0] if_id_inst,
    output logic        if_id_valid,
    output logic        if_id_pred_taken,  // Pass prediction to EX stage
    output logic [31:0] if_id_pred_target  // Pass prediction to EX stage
);

    // ========================================================================
    // Pipeline registers
    // ========================================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            if_id_pc <= 32'h0;
            if_id_pc_plus_4 <= 32'h4;
            if_id_inst <= 32'h0000_0013;  // NOP
            if_id_valid <= 1'b0;
            if_id_pred_taken <= 1'b0;
            if_id_pred_target <= 32'h0;
        end else if (flush_if) begin
            if_id_pc <= 32'h0;
            if_id_pc_plus_4 <= 32'h4;
            if_id_inst <= 32'h0000_0013;  // NOP
            if_id_valid <= 1'b0;
            if_id_pred_taken <= 1'b0;
            if_id_pred_target <= 32'h0;
        end else if (!stall_id) begin
            if_id_pc <= pc_if;
            if_id_pc_plus_4 <= pc_plus_4_if;
            if_id_inst <= instruction_if;
            if_id_valid <= if_valid;
            if_id_pred_taken <= if_pred_taken;
            if_id_pred_target <= if_pred_target;

            // Debug: Track all PC values (disabled for performance)
            // if (if_valid && (pc_if >= 32'h524 || pc_if < 32'h100)) begin
            //     $display("[IF/ID] Latch PC=0x%08x, Inst=0x%08x", pc_if, instruction_if);
            // end
        end else begin
            // Stall: hold current values
        end
    end

endmodule
