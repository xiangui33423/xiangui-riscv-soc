// GPU Register File - Per-thread registers
module gpu_regfile
    import gpu_pkg::*;
#(
    parameter int THREAD_ID = 0
)(
    input  logic clk,
    input  logic rst_n,

    // Read ports
    input  logic [4:0]  rs1_addr,
    input  logic [4:0]  rs2_addr,
    output logic [31:0] rs1_data,
    output logic [31:0] rs2_data,

    // Write port
    input  logic [4:0]  rd_addr,
    input  logic [31:0] rd_data,
    input  logic        rd_we,

    // External configuration write port
    input  logic [4:0]  cfg_addr,
    input  logic [31:0] cfg_data,
    input  logic        cfg_we
);

    logic [31:0] regs [NUM_REGS];

    // Read
    assign rs1_data = (rs1_addr == 5'h0) ? 32'h0 : regs[rs1_addr];
    assign rs2_data = (rs2_addr == 5'h0) ? 32'h0 : regs[rs2_addr];

    // Write
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < NUM_REGS; i++) begin
                regs[i] <= 32'h0;
            end
        end else if (cfg_we && cfg_addr != 5'h0) begin
            regs[cfg_addr] <= cfg_data;
        end else if (rd_we && rd_addr != 5'h0) begin
            regs[rd_addr] <= rd_data;
        end
    end

endmodule
