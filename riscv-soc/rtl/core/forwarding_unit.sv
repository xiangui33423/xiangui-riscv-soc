// ============================================================================
// Forwarding Unit
// ============================================================================
// Description: Detects data hazards and generates forwarding control signals
//              Forwards data from EX/MEM and MEM/WB stages to EX stage
// ============================================================================

module forwarding_unit (
    // Inputs from ID/EX stage
    input  logic [4:0]  id_ex_rs1_addr,
    input  logic [4:0]  id_ex_rs2_addr,

    // Inputs from EX/MEM stage
    input  logic [4:0]  ex_mem_rd_addr,
    input  logic        ex_mem_reg_write,
    input  logic        ex_mem_mem_read,  // NEW: Don't forward from loads in EX/MEM

    // Inputs from MEM/WB stage
    input  logic [4:0]  mem_wb_rd_addr,
    input  logic        mem_wb_reg_write,

    // Forwarding control outputs
    output logic [1:0]  forward_a,
    output logic [1:0]  forward_b
);

    // ========================================================================
    // Forwarding logic for operand A (rs1)
    // ========================================================================
    // Priority: EX/MEM > MEM/WB
    // forward_a encoding:
    //   2'b00: No forwarding (use ID/EX register value)
    //   2'b10: Forward from EX/MEM
    //   2'b01: Forward from MEM/WB

    always_comb begin
        forward_a = 2'b00;  // Default: no forwarding

        // EX hazard (forward from EX/MEM)
        // Do NOT forward from a load in EX/MEM: its data isn't available until MEM/WB
        if (ex_mem_reg_write &&
            !ex_mem_mem_read &&
            (ex_mem_rd_addr != 5'h0) &&
            (ex_mem_rd_addr == id_ex_rs1_addr)) begin
            forward_a = 2'b10;
        end
        // MEM hazard (forward from MEM/WB)
        // Only forward if not already forwarding from EX/MEM
        else if (mem_wb_reg_write &&
                 (mem_wb_rd_addr != 5'h0) &&
                 (mem_wb_rd_addr == id_ex_rs1_addr)) begin
            forward_a = 2'b01;
        end
    end

    // ========================================================================
    // Forwarding logic for operand B (rs2)
    // ========================================================================
    // Same priority as operand A

    always_comb begin
        forward_b = 2'b00;  // Default: no forwarding

        // EX hazard (forward from EX/MEM)
        // Do NOT forward from a load in EX/MEM: its data isn't available until MEM/WB
        if (ex_mem_reg_write &&
            !ex_mem_mem_read &&
            (ex_mem_rd_addr != 5'h0) &&
            (ex_mem_rd_addr == id_ex_rs2_addr)) begin
            forward_b = 2'b10;
        end
        // MEM hazard (forward from MEM/WB)
        else if (mem_wb_reg_write &&
                 (mem_wb_rd_addr != 5'h0) &&
                 (mem_wb_rd_addr == id_ex_rs2_addr)) begin
            forward_b = 2'b01;
        end
    end

endmodule
