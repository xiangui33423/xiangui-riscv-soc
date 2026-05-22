// ============================================================================
// MMU Testbench
// ============================================================================

module tb_mmu;
    logic clk, rst_n;
    logic [31:0] vaddr, satp, paddr;
    logic req, ack, fault;
    logic [31:0] ptw_mem_addr, ptw_mem_rdata;
    logic ptw_mem_req, ptw_mem_ack;

    mmu dut (.*);

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;
        req = 0;
        satp = 32'h8000_0000;
        ptw_mem_ack = 0;
        ptw_mem_rdata = 32'h0;
        #20 rst_n = 1;

        // Test TLB miss and page walk
        #10 vaddr = 32'h1000_0000;
        req = 1;
        #10 req = 0;

        #100 $display("MMU test completed");
        $finish;
    end
endmodule
