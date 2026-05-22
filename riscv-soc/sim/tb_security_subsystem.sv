// ============================================================================
// Security Subsystem Comprehensive Test
// ============================================================================
module tb_security_subsystem
    import noc_pkg::*;
();

    logic clk, rst_n;

    // NoC interfaces
    channel_fwd_t noc_tx, noc_rx;
    channel_fwd_t req_rx, mem_rx;
    channel_bwd_t noc_tx_bwd, noc_rx_bwd;

    // Config interface
    logic [31:0] cfg_araddr, cfg_awaddr, cfg_rdata, cfg_wdata;
    logic cfg_arvalid, cfg_awvalid, cfg_arready, cfg_awready;
    logic cfg_rvalid, cfg_wvalid, cfg_rready, cfg_wready;
    logic [3:0] cfg_wstrb;
    logic cfg_bvalid, cfg_bready;

    int pass_count = 0;
    int fail_count = 0;
    logic [31:0] rdata;

    // DUT
    security_subsystem_programmable #(
        .SECURITY_CPU_PROGRAM("../software/security_subsystem_cpu.mem")
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .cfg_araddr(cfg_araddr),
        .cfg_arvalid(cfg_arvalid),
        .cfg_arready(cfg_arready),
        .cfg_rdata(cfg_rdata),
        .cfg_rvalid(cfg_rvalid),
        .cfg_rready(cfg_rready),
        .cfg_awaddr(cfg_awaddr),
        .cfg_awvalid(cfg_awvalid),
        .cfg_awready(cfg_awready),
        .cfg_wdata(cfg_wdata),
        .cfg_wstrb(cfg_wstrb),
        .cfg_wvalid(cfg_wvalid),
        .cfg_wready(cfg_wready),
        .cfg_bvalid(cfg_bvalid),
        .cfg_bready(cfg_bready)
    );

    // Clock
    initial clk = 0;
    always #5 clk = ~clk;

    // Memory simulator
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            mem_rx <= '0;
        end else if (noc_tx.valid && noc_tx.flit.dst_addr == 8'hF0) begin
            mem_rx.valid <= 1'b1;
            mem_rx.flit.flit_type <= FLIT_SINGLE;
            mem_rx.flit.src_addr <= 8'hF0;
            mem_rx.flit.dst_addr <= 8'h11;
            mem_rx.flit.payload <= '0;
            mem_rx.flit.payload[40:9] <= 32'hABCD_1234;
            mem_rx.vc_id <= 2'b01;
        end else begin
            mem_rx <= '0;
        end
    end

    assign noc_tx_bwd.credit = 2'b11;
    assign noc_rx = mem_rx.valid ? mem_rx : req_rx;

    // Test tasks
    task send_noc_req(input logic [31:0] addr, input logic we, input logic [31:0] wdata);
        @(negedge clk);
        req_rx = '0;
        req_rx.valid = 1'b1;
        req_rx.flit.flit_type = FLIT_SINGLE;
        req_rx.flit.src_addr = 8'h00;
        req_rx.flit.dst_addr = 8'h11;
        req_rx.flit.payload[109] = we;
        req_rx.flit.payload[108:77] = addr;
        req_rx.flit.payload[76:45] = wdata;
        req_rx.flit.payload[44:41] = 4'hF;
        req_rx.vc_id = 2'b01;
        @(negedge clk);
        req_rx = '0;
    endtask

    task cfg_read(input logic [31:0] addr, output logic [31:0] data);
        @(negedge clk);
        cfg_araddr = addr;
        cfg_arvalid = 1'b1;
        cfg_rready = 1'b1;
        do @(posedge clk); while (!cfg_rvalid);
        data = cfg_rdata;
        @(negedge clk);
        cfg_arvalid = 1'b0;
        cfg_rready = 1'b0;
    endtask

    task cfg_write(input logic [31:0] addr, input logic [31:0] data);
        @(negedge clk);
        cfg_awaddr = addr;
        cfg_awvalid = 1'b1;
        cfg_wdata = data;
        cfg_wstrb = 4'hF;
        cfg_wvalid = 1'b1;
        cfg_bready = 1'b1;
        do @(posedge clk); while (!cfg_bvalid);
        @(negedge clk);
        cfg_awvalid = 1'b0;
        cfg_wvalid = 1'b0;
        cfg_bready = 1'b0;
    endtask

    task automatic check_forward_to_mem(input string msg);
        bit seen;
        seen = 1'b0;
        repeat (10) begin
            @(posedge clk);
            if (noc_tx.valid && noc_tx.flit.dst_addr == 8'hF0) begin
                seen = 1'b1;
            end
        end
        if (seen) begin
            $display("PASS: %s", msg);
            pass_count++;
        end else begin
            $display("FAIL: %s", msg);
            fail_count++;
        end
    endtask

    task automatic check_deny(input string msg);
        bit seen;
        seen = 1'b0;
        repeat (10) begin
            @(posedge clk);
            if (noc_tx.valid && noc_tx.flit.payload[40:9] == 32'hDEAD_BEEF) begin
                seen = 1'b1;
            end
        end
        if (seen) begin
            $display("PASS: %s", msg);
            pass_count++;
        end else begin
            $display("FAIL: %s", msg);
            fail_count++;
        end
    endtask

    // Main test
    initial begin
        rst_n = 0;
        req_rx = '0;
        mem_rx = '0;
        cfg_arvalid = 0; cfg_awvalid = 0; cfg_wvalid = 0;
        cfg_rready = 0; cfg_bready = 0;
        repeat(3) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("\n=== Test 1: Read default PMP config ===");
        cfg_read(32'h6010_0000, rdata);
        $display("Region 0 BASE: 0x%h", rdata);
        cfg_read(32'h6010_0008, rdata);
        $display("Region 0 CFG: 0x%h", rdata);

        $display("\n=== Test 2: Legal access to region 0 ===");
        send_noc_req(32'h0000_1000, 1'b0, 32'h0);
        check_forward_to_mem("Forwarded to memory");

        $display("\n=== Test 3: Write to read-only region 2 ===");
        send_noc_req(32'h9000_0000, 1'b1, 32'h1234);
        check_deny("Access denied");

        $display("\n=== Test 4: Configure new region ===");
        cfg_write(32'h6010_0030, 32'hA000_0000);  // Region 3 BASE
        cfg_write(32'h6010_0034, 32'h0FFF_FFFF);  // Region 3 MASK
        cfg_write(32'h6010_0038, 32'h0000_0003);  // Region 3 CFG (RW)
        cfg_read(32'h6010_0030, rdata);
        if (rdata == 32'hA000_0000) begin
            $display("PASS: Region configured");
            pass_count++;
        end else begin
            $display("FAIL: Config failed");
            fail_count++;
        end

        $display("\n=== Test 5: Access new region ===");
        send_noc_req(32'hA000_1000, 1'b0, 32'h0);
        check_forward_to_mem("New region accessible");

        $display("\n=== Test 6: Embedded security CPU ===");
        cfg_read(32'h6010_0080, rdata);
        if (rdata == 32'h5343_5055) begin
            $display("PASS: Security CPU ID present");
            pass_count++;
        end else begin
            $display("FAIL: Security CPU ID mismatch");
            fail_count++;
        end

        cfg_write(32'h6010_0084, 32'h0000_0001);  // enable
        repeat (200) @(posedge clk);

        cfg_read(32'h6010_0088, rdata);
        if ((rdata[3:0] == 4'b1111)) begin
            $display("PASS: Security CPU status active");
            pass_count++;
        end else begin
            $display("FAIL: Security CPU status bad 0x%08h", rdata);
            fail_count++;
        end

        cfg_read(32'h6010_0090, rdata);
        if (rdata != 32'h0) begin
            $display("PASS: Security CPU heartbeat advanced");
            pass_count++;
        end else begin
            $display("FAIL: Security CPU heartbeat stalled");
            fail_count++;
        end

        cfg_read(32'h6010_0098, rdata);
        if (rdata == 32'h0000_0000) begin
            $display("PASS: Security CPU sampled region0");
            pass_count++;
        end else begin
            $display("FAIL: Security CPU region0 sample mismatch");
            fail_count++;
        end

        cfg_read(32'h6010_00A0, rdata);
        if (rdata == 32'hA000_0000) begin
            $display("PASS: Security CPU sampled region3");
            pass_count++;
        end else begin
            $display("FAIL: Security CPU region3 sample mismatch");
            fail_count++;
        end

        repeat(5) @(posedge clk);
        $display("\n=== Test Summary ===");
        $display("PASS: %0d", pass_count);
        $display("FAIL: %0d", fail_count);
        $finish;
    end

endmodule
