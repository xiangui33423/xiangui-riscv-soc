// ============================================================================
// WB (Write-Back) Stage
// ============================================================================
// Description: Selects data to write back to register file
// ============================================================================

import riscv32i_pkg::*;

module wb_stage (
    // Inputs from MEM/WB pipeline registers
    input  logic [31:0] mem_wb_alu_result,
    input  logic [31:0] mem_wb_mem_data,
    input  logic [31:0] mem_wb_pc_plus_4,
    input  logic [1:0]  mem_wb_reg_src,

    // Output to register file
    output logic [31:0] wb_data
);

    // ========================================================================
    // Write-back data selection
    // ========================================================================

    always_comb begin
        case (mem_wb_reg_src)
            REG_SRC_ALU:   wb_data = mem_wb_alu_result;  // From ALU
            REG_SRC_MEM:   wb_data = mem_wb_mem_data;     // From memory
            REG_SRC_PC_4:  wb_data = mem_wb_pc_plus_4;    // PC + 4 (for JAL/JALR)
            default:       wb_data = mem_wb_alu_result;
        endcase
    end

endmodule
