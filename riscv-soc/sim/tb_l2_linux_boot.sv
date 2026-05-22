module tb_l2_linux_boot;
    import noc_pkg::*;

    localparam int MAX_CYCLES = 800_000_000;
    localparam int MEM_BYTES  = 64 * 1024 * 1024;
    localparam logic [63:0] DRAM_BASE = 64'h0000_0000_8000_0000;
    localparam logic [63:0] KERNEL_MAP_PHYS_ADDR = 64'h0000_0000_80af_4548;
    localparam logic [63:0] KERNEL_MAP_VIRT_ADDR = 64'h0000_0000_80af_4538;
    localparam logic [63:0] KERNEL_MAP_SIZE      = 64'h0000_0000_80af_4550;
    localparam logic [63:0] KERNEL_MAP_VA_PA_OFFSET = 64'h0000_0000_80af_4558;
    localparam logic [63:0] KERNEL_MAP_VA_KERNEL_PA_OFFSET = 64'h0000_0000_80af_4560;
    localparam logic [63:0] KERNEL_MAP_VA_KERNEL_PA_LINE = 64'h0000_0000_80af_4560;
    localparam logic [63:0] PHYS_RAM_BASE_ADDR   = 64'h0000_0000_80af_4580;
    localparam logic [63:0] SATP_MODE_ADDR       = 64'h0000_0000_80af_4578;
    localparam logic [63:0] TRAMPOLINE_PMD       = 64'h0000_0000_80ec_3000;
    localparam logic [63:0] TRAMPOLINE_PG_DIR    = 64'h0000_0000_80ec_5000;
    localparam logic [63:0] EARLY_PMD            = 64'h0000_0000_8080_4000;
    localparam logic [63:0] EARLY_PG_DIR         = 64'h0000_0000_8080_5000;
`ifdef LINUXBOOT_DEBUG
    localparam bit DEBUG_ENABLE = 1'b1;
`else
    localparam bit DEBUG_ENABLE = 1'b0;
`endif

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    channel_fwd_t noc_tx;
    channel_bwd_t noc_tx_bwd;
    channel_fwd_t noc_rx;
    channel_bwd_t noc_rx_bwd;

    logic        done, pass;
    logic [31:0] host_status;
    integer      cycle = 0;
    integer      match_idx = 0;
    integer      gpu_match_idx = 0;
    integer      sec_match_idx = 0;
    logic        init_seen = 1'b0;
    logic        gpu_seen = 1'b0;
    logic        security_seen = 1'b0;
    logic        first_illegal_dumped = 1'b0;
    integer      replay_trace_left = 0;
    logic [63:0] last_satp = 64'h0;
    logic        l2_dc_aw_pending = 1'b0;
    logic [63:0] l2_dc_aw_hold = 64'h0;
    logic        mem_aw_pending = 1'b0;
    logic [63:0] mem_aw_hold = 64'h0;

    localparam int SUCCESS_LEN = 15;
    localparam int GPU_LEN     = 14;
    localparam int SEC_LEN     = 19;
    logic [7:0] success_msg [0:SUCCESS_LEN-1];
    logic [7:0] gpu_msg [0:GPU_LEN-1];
    logic [7:0] sec_msg [0:SEC_LEN-1];

    wire uart_write = dut.u_mmio.u_uart.req &&
                      dut.u_mmio.u_uart.we &&
                      (dut.u_mmio.u_uart.addr[7:0] == 8'h00) &&
                      !dut.u_mmio.u_uart.lcr[7];
    wire [7:0] uart_ch = dut.u_mmio.u_uart.wdata[7:0];

    assign noc_tx_bwd.credit = '1;
    assign noc_rx = '0;

    function automatic [63:0] mem64(input logic [63:0] addr);
        int word_index;
        begin
            word_index = int'((addr - DRAM_BASE) >> 2);
            mem64 = {dut.gen_local_mem.main_mem.mem[word_index + 1],
                     dut.gen_local_mem.main_mem.mem[word_index]};
        end
    endfunction

    l2_cpu_noc_mailbox_node #(
        .NODE_ID(0),
        .PEER_ID(1),
        .ENABLE_GPU(1'b1),
        .MEM_BYTES(MEM_BYTES),
        .PROGRAM_HEX("software/linux_boot_image.hex"),
        .DRAM_BASE(DRAM_BASE),
        .RESET_PC(DRAM_BASE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .done(done),
        .pass(pass),
        .host_status(host_status),
        .shared_rd_req(),
        .shared_rd_addr(),
        .shared_rd_data(32'h0),
        .shared_rd_ack(1'b0),
        .shared_wr_req(),
        .shared_wr_addr(),
        .shared_wr_data(),
        .shared_wr_ack(1'b0),
        .ext_mem_araddr(),
        .ext_mem_arvalid(),
        .ext_mem_arready(1'b0),
        .ext_mem_rdata(128'h0),
        .ext_mem_rvalid(1'b0),
        .ext_mem_rready(),
        .ext_mem_awaddr(),
        .ext_mem_awvalid(),
        .ext_mem_awready(1'b0),
        .ext_mem_wdata(),
        .ext_mem_wstrb(),
        .ext_mem_wvalid(),
        .ext_mem_wready(1'b0),
        .ext_mem_bvalid(1'b0),
        .ext_mem_bready(),
        .cache_inv_valid(1'b0),
        .cache_inv_addr(64'h0),
        .cache_inv_ready()
    );

    initial begin
        success_msg[0]  = "<";
        success_msg[1]  = "L";
        success_msg[2]  = "I";
        success_msg[3]  = "N";
        success_msg[4]  = "U";
        success_msg[5]  = "X";
        success_msg[6]  = "-";
        success_msg[7]  = "I";
        success_msg[8]  = "N";
        success_msg[9]  = "I";
        success_msg[10] = "T";
        success_msg[11] = "-";
        success_msg[12] = "O";
        success_msg[13] = "K";
        success_msg[14] = ">";

        gpu_msg[0]  = "<";
        gpu_msg[1]  = "L";
        gpu_msg[2]  = "I";
        gpu_msg[3]  = "N";
        gpu_msg[4]  = "U";
        gpu_msg[5]  = "X";
        gpu_msg[6]  = "-";
        gpu_msg[7]  = "G";
        gpu_msg[8]  = "P";
        gpu_msg[9]  = "U";
        gpu_msg[10] = "-";
        gpu_msg[11] = "O";
        gpu_msg[12] = "K";
        gpu_msg[13] = ">";

        sec_msg[0]  = "<";
        sec_msg[1]  = "L";
        sec_msg[2]  = "I";
        sec_msg[3]  = "N";
        sec_msg[4]  = "U";
        sec_msg[5]  = "X";
        sec_msg[6]  = "-";
        sec_msg[7]  = "S";
        sec_msg[8]  = "E";
        sec_msg[9]  = "C";
        sec_msg[10] = "U";
        sec_msg[11] = "R";
        sec_msg[12] = "I";
        sec_msg[13] = "T";
        sec_msg[14] = "Y";
        sec_msg[15] = "-";
        sec_msg[16] = "O";
        sec_msg[17] = "K";
        sec_msg[18] = ">";
    end

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;

            if (dut.u_cpu.l2_dc_awvalid && dut.u_cpu.l2_dc_awready) begin
                l2_dc_aw_pending <= 1'b1;
                l2_dc_aw_hold    <= dut.u_cpu.l2_dc_awaddr;
            end else if (dut.u_cpu.l2_dc_wvalid && dut.u_cpu.l2_dc_wready) begin
                l2_dc_aw_pending <= 1'b0;
            end

            if (dut.u_cpu.mem_awvalid && dut.u_cpu.mem_awready) begin
                mem_aw_pending <= 1'b1;
                mem_aw_hold    <= dut.u_cpu.mem_awaddr;
            end else if (dut.u_cpu.mem_wvalid && dut.u_cpu.mem_wready) begin
                mem_aw_pending <= 1'b0;
            end

            if (uart_write) begin
                if (!init_seen) begin
                    if (uart_ch == success_msg[match_idx])
                        match_idx <= match_idx + 1;
                    else if (uart_ch == success_msg[0])
                        match_idx <= 1;
                    else
                        match_idx <= 0;

                    if ((match_idx == SUCCESS_LEN - 1) && (uart_ch == success_msg[SUCCESS_LEN - 1]))
                        init_seen <= 1'b1;
                end

                if (!gpu_seen) begin
                    if (uart_ch == gpu_msg[gpu_match_idx])
                        gpu_match_idx <= gpu_match_idx + 1;
                    else if (uart_ch == gpu_msg[0])
                        gpu_match_idx <= 1;
                    else
                        gpu_match_idx <= 0;

                    if ((gpu_match_idx == GPU_LEN - 1) && (uart_ch == gpu_msg[GPU_LEN - 1]))
                        gpu_seen <= 1'b1;
                end

                if (!security_seen) begin
                    if (uart_ch == sec_msg[sec_match_idx])
                        sec_match_idx <= sec_match_idx + 1;
                    else if (uart_ch == sec_msg[0])
                        sec_match_idx <= 1;
                    else
                        sec_match_idx <= 0;

                    if ((sec_match_idx == SEC_LEN - 1) && (uart_ch == sec_msg[SEC_LEN - 1]))
                        security_seen <= 1'b1;
                end

            end

            if (init_seen && security_seen && gpu_seen) begin
                $display("\nPASS: Linux boot reached init userspace banner, security driver demo, and GPU demo");
                $display("cycles=%0d host_status=0x%08h pc=0x%016h", cycle, host_status, dut.u_cpu.u_cpu.pc);
                $finish;
            end

            if (DEBUG_ENABLE && (dut.u_cpu.u_cpu.csr_satp != last_satp)) begin
                $display("DEBUG:satp-change cyc=%0d pc=0x%016h satp=0x%016h csr_wdata=0x%016h csr_addr=0x%03h csr_cmd=%0d",
                         cycle,
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.csr_satp,
                         dut.u_cpu.u_cpu.csr_wdata_ex,
                         dut.u_cpu.u_cpu.is_ex_csr_addr_0,
                         dut.u_cpu.u_cpu.csr_cmd_ex);
                last_satp <= dut.u_cpu.u_cpu.csr_satp;
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.core_dmem_awvalid &&
                (dut.u_cpu.core_dmem_addr_exact[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:satp-mode-store cyc=%0d addr=0x%016h wdata=0x%032h wstrb=0x%04h dcache_state=%0d",
                         cycle,
                         dut.u_cpu.core_dmem_addr_exact,
                         dut.u_cpu.core_dmem_wdata,
                         dut.u_cpu.core_dmem_wstrb,
                         dut.u_cpu.u_dcache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.core_dmem_arvalid &&
                (dut.u_cpu.core_dmem_addr_for_cache[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:satp-mode-load-req cyc=%0d addr=0x%016h dcache_state=%0d req_hit=%0d l2_state=%0d",
                         cycle,
                         dut.u_cpu.core_dmem_addr_for_cache,
                         dut.u_cpu.u_dcache.state,
                         dut.u_cpu.u_dcache.req_hit,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.core_dmem_rvalid &&
                (dut.u_cpu.u_cpu.u_lsu.addr_reg[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:satp-mode-load-rsp cyc=%0d addr=0x%016h line=0x%032h dcache_state=%0d l2_state=%0d",
                         cycle,
                         dut.u_cpu.u_cpu.u_lsu.addr_reg,
                         dut.u_cpu.core_dmem_rdata,
                         dut.u_cpu.u_dcache.state,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.l2_dc_awvalid &&
                (dut.u_cpu.l2_dc_awaddr[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:l1wb-satp-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h dcache_wb_state=%0d",
                         cycle,
                         dut.u_cpu.l2_dc_awaddr,
                         dut.u_cpu.l2_dc_wdata,
                         dut.u_cpu.l2_dc_wstrb,
                         dut.u_cpu.u_dcache.wb_state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.l2_dc_wvalid && dut.u_cpu.l2_dc_wready &&
                l2_dc_aw_pending &&
                (l2_dc_aw_hold[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:l1w-satp-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h",
                         cycle,
                         l2_dc_aw_hold,
                         dut.u_cpu.l2_dc_wdata,
                         dut.u_cpu.l2_dc_wstrb);
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.mem_awvalid &&
                (dut.u_cpu.mem_awaddr[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:l2wb-satp-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h l2_state=%0d",
                         cycle,
                         dut.u_cpu.mem_awaddr,
                         dut.u_cpu.mem_wdata,
                         dut.u_cpu.mem_wstrb,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 1_000_000) &&
                dut.u_cpu.mem_wvalid && dut.u_cpu.mem_wready &&
                mem_aw_pending &&
                (mem_aw_hold[63:4] == SATP_MODE_ADDR[63:4])) begin
                $display("DEBUG:l2w-satp-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h l2_state=%0d",
                         cycle,
                         mem_aw_hold,
                         dut.u_cpu.mem_wdata,
                         dut.u_cpu.mem_wstrb,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.core_dmem_awvalid &&
                (dut.u_cpu.core_dmem_addr_exact[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:vakpa-store cyc=%0d addr=0x%016h wdata=0x%032h wstrb=0x%04h",
                         cycle,
                         dut.u_cpu.core_dmem_addr_exact,
                         dut.u_cpu.core_dmem_wdata,
                         dut.u_cpu.core_dmem_wstrb);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.core_dmem_arvalid &&
                (dut.u_cpu.core_dmem_addr_for_cache[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:vakpa-load-req cyc=%0d addr=0x%016h dcache_state=%0d l2_state=%0d",
                         cycle,
                         dut.u_cpu.core_dmem_addr_for_cache,
                         dut.u_cpu.u_dcache.state,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.core_dmem_rvalid &&
                (dut.u_cpu.u_cpu.u_lsu.addr_reg[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:vakpa-load-rsp cyc=%0d addr=0x%016h line=0x%032h",
                         cycle,
                         dut.u_cpu.u_cpu.u_lsu.addr_reg,
                         dut.u_cpu.core_dmem_rdata);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.l2_dc_awvalid &&
                (dut.u_cpu.l2_dc_awaddr[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:l1wb-vakpa-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h",
                         cycle,
                         dut.u_cpu.l2_dc_awaddr,
                         dut.u_cpu.l2_dc_wdata,
                         dut.u_cpu.l2_dc_wstrb);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.l2_dc_wvalid && dut.u_cpu.l2_dc_wready &&
                l2_dc_aw_pending &&
                (l2_dc_aw_hold[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:l1w-vakpa-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h",
                         cycle,
                         l2_dc_aw_hold,
                         dut.u_cpu.l2_dc_wdata,
                         dut.u_cpu.l2_dc_wstrb);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.mem_awvalid &&
                (dut.u_cpu.mem_awaddr[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:l2wb-vakpa-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h l2_state=%0d",
                         cycle,
                         dut.u_cpu.mem_awaddr,
                         dut.u_cpu.mem_wdata,
                         dut.u_cpu.mem_wstrb,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 3_000_000) &&
                dut.u_cpu.mem_wvalid && dut.u_cpu.mem_wready &&
                mem_aw_pending &&
                (mem_aw_hold[63:4] == KERNEL_MAP_VA_KERNEL_PA_LINE[63:4])) begin
                $display("DEBUG:l2w-vakpa-line cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h l2_state=%0d",
                         cycle,
                         mem_aw_hold,
                         dut.u_cpu.mem_wdata,
                         dut.u_cpu.mem_wstrb,
                         dut.u_cpu.u_l2cache.state);
            end

            if (DEBUG_ENABLE &&
                (cycle < 4_000_000) &&
                dut.u_cpu.mem_wvalid && dut.u_cpu.mem_wready &&
                mem_aw_pending &&
                (mem_aw_hold >= EARLY_PMD) &&
                (mem_aw_hold < (EARLY_PMD + 64'h40))) begin
                $display("DEBUG:l2w-early-pmd cyc=%0d awaddr=0x%016h wdata=0x%032h wstrb=0x%04h",
                         cycle,
                         mem_aw_hold,
                         dut.u_cpu.mem_wdata,
                         dut.u_cpu.mem_wstrb);
            end

            if (DEBUG_ENABLE &&
                (dut.u_cpu.u_cpu.csr_cmd_ex != 2'b00) &&
                (dut.u_cpu.u_cpu.is_ex_csr_addr_0 == 12'h180)) begin
                $display("DEBUG:satp-write cyc=%0d is_ex_pc=0x%016h wdata=0x%016h priv=%0d old_satp=0x%016h",
                         cycle,
                         dut.u_cpu.u_cpu.is_ex_pc,
                         dut.u_cpu.u_cpu.csr_wdata_ex,
                         dut.u_cpu.u_cpu.csr_current_priv,
                         dut.u_cpu.u_cpu.csr_satp);
                if (dut.u_cpu.u_cpu.csr_wdata_ex[59:44] == 16'hffff) begin
                    $display("DEBUG:weird-satp-write kernel_map.va_pa=0x%016h kernel_map.va_kernel_pa=0x%016h phys_ram_base=0x%016h satp_mode=0x%016h",
                             mem64(KERNEL_MAP_VA_PA_OFFSET),
                             mem64(KERNEL_MAP_VA_KERNEL_PA_OFFSET),
                             mem64(PHYS_RAM_BASE_ADDR),
                             mem64(SATP_MODE_ADDR));
                end
            end

            if ((cycle != 0) && ((cycle % 25_000_000) == 0)) begin
                $display("\n[progress] cycles=%0d pc=0x%016h priv=%0d satp=0x%016h",
                         cycle,
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.csr_current_priv,
                         dut.u_cpu.u_cpu.csr_satp);
            end

            if (DEBUG_ENABLE &&
                !first_illegal_dumped &&
                (dut.u_cpu.u_cpu.u_csr.scause == 64'd2) &&
                (dut.u_cpu.u_cpu.u_csr.sepc != 64'h0)) begin
                first_illegal_dumped <= 1'b1;
                $display("DEBUG:first-illegal cycles=%0d pc=0x%016h sepc=0x%016h stval=0x%016h satp=0x%016h satp_mode_mem=0x%016h itlb_hit=%0d itlb_paddr=0x%016h ptw_busy=%0d",
                         cycle,
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.u_csr.sepc,
                         dut.u_cpu.u_cpu.u_csr.stval,
                         dut.u_cpu.u_cpu.csr_satp,
                         mem64(SATP_MODE_ADDR),
                         dut.u_cpu.u_cpu.itlb_hit,
                         dut.u_cpu.u_cpu.itlb_paddr,
                         dut.u_cpu.u_cpu.ptw_busy);
                for (int ti = 0; ti < 4; ti++) begin
                    $display("DEBUG:itlb[%0d] valid=%0d level=%0d vpn=0x%07h ppn=0x%011h flags=0x%02h", ti,
                             dut.u_cpu.u_cpu.u_itlb.valid_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.level_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.vpn_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.ppn_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.flags_array[ti]);
                end
            end

            if (done) begin
                $display("\nFAIL: host_status finished before Linux init banner host_status=0x%08h", host_status);
                $display("cycles=%0d pc=0x%016h mcause=0x%016h mtval=0x%016h scause=0x%016h stval=0x%016h", cycle,
                         dut.u_cpu.u_cpu.pc,
                         dut.u_cpu.u_cpu.u_csr.mcause,
                         dut.u_cpu.u_cpu.u_csr.mtval,
                         dut.u_cpu.u_cpu.u_csr.scause,
                         dut.u_cpu.u_cpu.u_csr.stval);
                $finish;
            end

            if (cycle >= MAX_CYCLES) begin
                $display("\nTIMEOUT: Linux boot did not reach init/GPU banners");
                $display("init_seen=%0d gpu_seen=%0d", init_seen, gpu_seen);
                $display("cycles=%0d host_status=0x%08h pc=0x%016h priv=%0d", cycle, host_status,
                         dut.u_cpu.u_cpu.pc, dut.u_cpu.u_cpu.csr_current_priv);
                $display("mcause=0x%016h mtval=0x%016h scause=0x%016h stval=0x%016h mepc=0x%016h sepc=0x%016h satp=0x%016h", 
                         dut.u_cpu.u_cpu.u_csr.mcause,
                         dut.u_cpu.u_cpu.u_csr.mtval,
                         dut.u_cpu.u_cpu.u_csr.scause,
                         dut.u_cpu.u_cpu.u_csr.stval,
                         dut.u_cpu.u_cpu.u_csr.mepc,
                         dut.u_cpu.u_cpu.u_csr.sepc,
                         dut.u_cpu.u_cpu.csr_satp);
                $display("satp_mode=0x%016h kernel_map.phys_addr=0x%016h kernel_map.va_pa=0x%016h kernel_map.va_kernel_pa=0x%016h phys_ram_base=0x%016h",
                         mem64(SATP_MODE_ADDR),
                         mem64(KERNEL_MAP_PHYS_ADDR),
                         mem64(KERNEL_MAP_VA_PA_OFFSET),
                         mem64(KERNEL_MAP_VA_KERNEL_PA_OFFSET),
                         mem64(PHYS_RAM_BASE_ADDR));
                $display("kernel_map.virt_addr=0x%016h kernel_map.size=0x%016h",
                         mem64(KERNEL_MAP_VIRT_ADDR),
                         mem64(KERNEL_MAP_SIZE));
                $display("trampoline_pmd[0]=0x%016h trampoline_pmd[1]=0x%016h trampoline_pmd[2]=0x%016h",
                         mem64(TRAMPOLINE_PMD + (64'd0 * 8)),
                         mem64(TRAMPOLINE_PMD + (64'd1 * 8)),
                         mem64(TRAMPOLINE_PMD + (64'd2 * 8)));
                $display("trampoline_pmd[3]=0x%016h trampoline_pmd[4]=0x%016h trampoline_pmd[5]=0x%016h",
                         mem64(TRAMPOLINE_PMD + (64'd3 * 8)),
                         mem64(TRAMPOLINE_PMD + (64'd4 * 8)),
                         mem64(TRAMPOLINE_PMD + (64'd5 * 8)));
                $display("trampoline_pg_dir[510]=0x%016h",
                         mem64(TRAMPOLINE_PG_DIR + (64'd510 * 8)));
                $display("early_pmd[0]=0x%016h early_pmd[1]=0x%016h early_pmd[2]=0x%016h",
                         mem64(EARLY_PMD + (64'd0 * 8)),
                         mem64(EARLY_PMD + (64'd1 * 8)),
                         mem64(EARLY_PMD + (64'd2 * 8)));
                $display("early_pmd[3]=0x%016h early_pmd[4]=0x%016h early_pmd[5]=0x%016h",
                         mem64(EARLY_PMD + (64'd3 * 8)),
                         mem64(EARLY_PMD + (64'd4 * 8)),
                         mem64(EARLY_PMD + (64'd5 * 8)));
                $display("early_pg_dir[0]=0x%016h early_pg_dir[510]=0x%016h",
                         mem64(EARLY_PG_DIR + (64'd0 * 8)),
                         mem64(EARLY_PG_DIR + (64'd510 * 8)));
                for (int ti = 0; ti < 4; ti++) begin
                    $display("itlb[%0d]: valid=%0d level=%0d vpn=0x%07h ppn=0x%011h flags=0x%02h", ti,
                             dut.u_cpu.u_cpu.u_itlb.valid_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.level_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.vpn_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.ppn_array[ti],
                             dut.u_cpu.u_cpu.u_itlb.flags_array[ti]);
                end
                $finish;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        $display("=== L2 Linux boot test ===");
    end
endmodule
