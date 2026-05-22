// GPU Processing Core - Single SIMD execution unit
module gpu_core
    import gpu_pkg::*;
#(
    parameter int CORE_ID = 0
)(
    input  logic clk,
    input  logic rst_n,

    // Control
    input  logic        enable,
    input  logic [31:0] inst,
    input  logic        inst_valid,
    output logic        done,

    // Register file access
    input  logic [31:0] rs1_data,
    input  logic [31:0] rs2_data,
    output logic [4:0]  rd_addr,
    output logic [31:0] rd_data,
    output logic        rd_we,

    // Shared memory interface
    output logic [11:0] sh_addr,
    output logic [31:0] sh_wdata,
    output logic        sh_we,
    input  logic [31:0] sh_rdata,

    // Global memory interface
    output logic [31:0] gl_addr,
    output logic [31:0] gl_wdata,
    output logic        gl_we,
    input  logic [31:0] gl_rdata,
    output logic        gl_req,
    input  logic        gl_ack,

    // Barrier
    output logic        barrier_req,
    input  logic        barrier_ack
);

    // Decode instruction
    gpu_opcode_e opcode;
    logic [4:0] rs1, rs2, rd;

    assign opcode = gpu_opcode_e'(inst[31:26]);
    assign rd  = inst[25:21];
    assign rs1 = inst[20:16];
    assign rs2 = inst[15:11];

    // ALU
    logic [31:0] alu_result;
    logic signed [31:0] rs1_signed, rs2_signed;
    assign rs1_signed = signed'(rs1_data);
    assign rs2_signed = signed'(rs2_data);

    always_comb begin
        alu_result = 32'h0;
        case (opcode)
            GPU_ADD:  alu_result = rs1_data + rs2_data;
            GPU_SUB:  alu_result = rs1_data - rs2_data;
            GPU_MUL:  alu_result = rs1_data * rs2_data;
            GPU_AND:  alu_result = rs1_data & rs2_data;
            GPU_OR:   alu_result = rs1_data | rs2_data;
            GPU_XOR:  alu_result = rs1_data ^ rs2_data;
            GPU_SLL:  alu_result = rs1_data << rs2_data[4:0];
            GPU_SRL:  alu_result = rs1_data >> rs2_data[4:0];
            GPU_SRA:  alu_result = rs1_signed >>> rs2_data[4:0];
            GPU_SLT:  alu_result = {31'h0, rs1_signed < rs2_signed};
            GPU_SLTU: alu_result = {31'h0, rs1_data < rs2_data};
            default:  alu_result = 32'h0;
        endcase
    end

    // Memory access
    logic [31:0] mem_offset;
    logic [31:0] mem_offset_load;
    logic [31:0] mem_offset_store;
    logic [31:0] sh_addr_full;
    assign mem_offset_load  = {{16{inst[15]}}, inst[15:0]};
    assign mem_offset_store = {{21{inst[10]}}, inst[10:0]};
    assign mem_offset = ((opcode == GPU_STORESH) || (opcode == GPU_STOREGL)) ?
                        mem_offset_store : mem_offset_load;

    // Shared memory
    assign sh_addr_full = (rs1_data + mem_offset) & 32'h00000fff;
    assign sh_addr = sh_addr_full[11:0];
    assign sh_wdata = rs2_data;
    assign sh_we = enable && inst_valid && (opcode == GPU_STORESH);

    // Global memory
    assign gl_addr = rs1_data + mem_offset;
    assign gl_wdata = rs2_data;
    assign gl_we = (opcode == GPU_STOREGL);
    assign gl_req = enable && inst_valid &&
                    (opcode == GPU_LOADGL || opcode == GPU_STOREGL);

    // Barrier
    logic barrier_wait;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            barrier_wait <= 1'b0;
        end else if (opcode == GPU_BARRIER && enable) begin
            barrier_wait <= 1'b1;
        end else if (barrier_ack) begin
            barrier_wait <= 1'b0;
        end
    end
    assign barrier_req = barrier_wait;

    // Write back
    logic [31:0] wb_data;
    always_comb begin
        case (opcode)
            GPU_LOADSH:  wb_data = sh_rdata;
            GPU_LOADGL:  wb_data = gl_rdata;
            default:     wb_data = alu_result;
        endcase
    end

    assign rd_addr = rd;
    assign rd_data = wb_data;
    assign rd_we = enable && inst_valid && !barrier_wait &&
                   (((opcode == GPU_ADD)  || (opcode == GPU_SUB)  ||
                     (opcode == GPU_MUL)  || (opcode == GPU_AND)  ||
                     (opcode == GPU_OR)   || (opcode == GPU_XOR)  ||
                     (opcode == GPU_SLL)  || (opcode == GPU_SRL)  ||
                     (opcode == GPU_SRA)  || (opcode == GPU_SLT)  ||
                     (opcode == GPU_SLTU) || (opcode == GPU_LOADSH)) ||
                    ((opcode == GPU_LOADGL) && gl_ack));

    assign done = (opcode == GPU_HALT) || (!enable);

endmodule
