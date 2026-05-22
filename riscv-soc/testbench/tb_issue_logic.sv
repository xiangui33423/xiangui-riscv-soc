// ============================================================================
// Issue Logic Testbench
// ============================================================================

module tb_issue_logic;
    logic [31:0] inst0, inst1;
    logic [4:0] rs1_0, rs2_0, rd_0, rs1_1, rs2_1, rd_1;
    logic mem_op_0, mem_op_1, branch_0, branch_1, system_0, system_1;
    logic issue_dual, stall_inst1;

    issue_logic dut (.*);

    initial begin
        // Test 1: No hazard
        rs1_0 = 5'd1; rs2_0 = 5'd2; rd_0 = 5'd3;
        rs1_1 = 5'd4; rs2_1 = 5'd5; rd_1 = 5'd6;
        mem_op_0 = 0; mem_op_1 = 0; branch_0 = 0; branch_1 = 0; system_0 = 0; system_1 = 0;
        #10 $display("No hazard: issue_dual=%b", issue_dual);

        // Test 2: RAW hazard
        rs1_1 = 5'd3;
        #10 $display("RAW hazard: issue_dual=%b", issue_dual);

        // Test 3: Struct hazard
        rs1_1 = 5'd4; mem_op_0 = 1; mem_op_1 = 1;
        #10 $display("Struct hazard: issue_dual=%b", issue_dual);

        // Test 4: System hazard
        mem_op_0 = 0; mem_op_1 = 0; system_1 = 1;
        #10 $display("System hazard: issue_dual=%b", issue_dual);

        $finish;
    end
endmodule
