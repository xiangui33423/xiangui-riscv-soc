`ifndef XIANGUI24_SECURITY_SUBSYSTEM_PROGRAMMABLE_SV
`define XIANGUI24_SECURITY_SUBSYSTEM_PROGRAMMABLE_SV
// ============================================================================
// Security Subsystem with Configuration Interface
// ============================================================================
// OpenTitan-style security subsystem with software-programmable interface
// - PMP regions configurable via register interface
// - Separate data path (NoC) and control path (config registers)
// ============================================================================
module security_subsystem_programmable
    import noc_pkg::*;
#(
    parameter logic [7:0] NODE_ID = 8'h11,
    parameter logic [7:0] MEM_NODE_ID = 8'hF0,
    parameter int NUM_REGIONS = 8,
    parameter int CFG_BASE_ADDR = 32'h6010_0000,
    parameter bit ENABLE_SECURITY_CPU = 1'b1,
    parameter string SECURITY_CPU_PROGRAM = "software/security_subsystem_cpu.mem"
)(
    input  logic clk,
    input  logic rst_n,

    // NoC data path
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd,

    // Configuration interface (AXI-Lite slave)
    input  logic [31:0] cfg_araddr,
    input  logic        cfg_arvalid,
    output logic        cfg_arready,
    output logic [31:0] cfg_rdata,
    output logic        cfg_rvalid,
    input  logic        cfg_rready,
    input  logic [31:0] cfg_awaddr,
    input  logic        cfg_awvalid,
    output logic        cfg_awready,
    input  logic [31:0] cfg_wdata,
    input  logic [3:0]  cfg_wstrb,
    input  logic        cfg_wvalid,
    output logic        cfg_wready,
    output logic        cfg_bvalid,
    input  logic        cfg_bready
);

    // PMP Configuration Registers
    // Register map (per region, 4 registers):
    //   0x00: BASE_ADDR
    //   0x04: MASK
    //   0x08: CONFIG (bits: [0]=R, [1]=W, [2]=X, [3]=LOCK)
    //   0x0C: reserved
    //
    // Embedded security CPU extension:
    //   0x80: SECURITY_CPU_ID       ("SCPU")
    //   0x84: SECURITY_CPU_CTRL     [0]=enable [1]=soft_reset [2]=clear_heartbeat
    //   0x88: SECURITY_CPU_STATUS   [0]=present [1]=enabled [2]=running [3]=done
    //   0x8C: SECURITY_CPU_PC
    //   0x90: SECURITY_CPU_HEARTBEAT
    //   0x94: SECURITY_CPU_SCAN_COUNT
    //   0x98: SECURITY_CPU_LAST_REGION0_BASE
    //   0x9C: SECURITY_CPU_LAST_REGION0_CFG
    //   0xA0: SECURITY_CPU_LAST_REGION3_BASE
    //   0xA4: SECURITY_CPU_LAST_REGION3_CFG

    logic [31:0] pmp_base [NUM_REGIONS];
    logic [31:0] pmp_mask [NUM_REGIONS];
    logic [3:0]  pmp_cfg [NUM_REGIONS];  // {LOCK, X, W, R}

    localparam logic [7:0]  SECURITY_CPU_ID_OFF      = 8'h80;
    localparam logic [7:0]  SECURITY_CPU_CTRL_OFF    = 8'h84;
    localparam logic [7:0]  SECURITY_CPU_STATUS_OFF  = 8'h88;
    localparam logic [7:0]  SECURITY_CPU_PC_OFF      = 8'h8C;
    localparam logic [7:0]  SECURITY_CPU_HEART_OFF   = 8'h90;
    localparam logic [7:0]  SECURITY_CPU_SCAN_OFF    = 8'h94;
    localparam logic [7:0]  SECURITY_CPU_R0_BASE_OFF = 8'h98;
    localparam logic [7:0]  SECURITY_CPU_R0_CFG_OFF  = 8'h9C;
    localparam logic [7:0]  SECURITY_CPU_R3_BASE_OFF = 8'hA0;
    localparam logic [7:0]  SECURITY_CPU_R3_CFG_OFF  = 8'hA4;
    localparam logic [31:0] SECURITY_CPU_ID_VALUE    = 32'h5343_5055; // "SCPU"

    logic        security_cpu_enable;
    logic        security_cpu_seen_commit;
    logic [31:0] security_cpu_status_reg;
    logic [31:0] security_cpu_heartbeat;
    logic [31:0] security_cpu_scan_count;
    logic [31:0] security_cpu_last_region0_base;
    logic [3:0]  security_cpu_last_region0_cfg;
    logic [31:0] security_cpu_last_region3_base;
    logic [3:0]  security_cpu_last_region3_cfg;
    logic        security_cpu_soft_reset;

    localparam logic [31:0] SECURITY_CPU_MMIO_BASE = 32'h4000_0000;
    localparam logic [31:0] SECURITY_CPU_MMIO_MASK = 32'hFFFF_FFC0;
    localparam int SECURITY_CPU_IMEM_WORDS = 256;
    localparam int SECURITY_CPU_DMEM_BYTES = 1024;

    logic [31:0] security_cpu_imem [0:SECURITY_CPU_IMEM_WORDS-1];
    logic [7:0]  security_cpu_dmem [0:SECURITY_CPU_DMEM_BYTES-1];

    logic [31:0] security_cpu_debug_pc;
    logic [31:0] security_cpu_debug_inst;
    logic        security_cpu_wb_inst_commit;

    logic [31:0] security_cpu_i_axi_araddr;
    logic [2:0]  security_cpu_i_axi_arprot;
    logic        security_cpu_i_axi_arvalid;
    logic        security_cpu_i_axi_arready;
    logic [127:0] security_cpu_i_axi_rdata;
    logic [1:0]  security_cpu_i_axi_rresp;
    logic        security_cpu_i_axi_rvalid;
    logic        security_cpu_i_axi_rready;

    logic [31:0] security_cpu_d_axi_araddr;
    logic [2:0]  security_cpu_d_axi_arprot;
    logic        security_cpu_d_axi_arvalid;
    logic        security_cpu_d_axi_arready;
    logic [127:0] security_cpu_d_axi_rdata;
    logic [1:0]  security_cpu_d_axi_rresp;
    logic        security_cpu_d_axi_rvalid;
    logic        security_cpu_d_axi_rready;
    logic [31:0] security_cpu_d_axi_awaddr;
    logic [2:0]  security_cpu_d_axi_awprot;
    logic        security_cpu_d_axi_awvalid;
    logic        security_cpu_d_axi_awready;
    logic [127:0] security_cpu_d_axi_wdata;
    logic [15:0] security_cpu_d_axi_wstrb;
    logic        security_cpu_d_axi_wvalid;
    logic        security_cpu_d_axi_wready;
    logic [1:0]  security_cpu_d_axi_bresp;
    logic        security_cpu_d_axi_bvalid;
    logic        security_cpu_d_axi_bready;

    logic        security_cpu_inst_addr_misaligned;
    logic        security_cpu_illegal_inst;
    logic        security_cpu_load_addr_misaligned;
    logic        security_cpu_store_addr_misaligned;
    logic        security_cpu_ecall_exception;
    logic        security_cpu_ebreak_exception;
    logic        security_cpu_perf_icache_stall;
    logic        security_cpu_perf_dcache_stall;
    logic        security_cpu_perf_data_stall;
    logic        security_cpu_perf_ctrl_flush;
    logic        security_cpu_perf_muldiv_stall;
    logic        security_cpu_perf_branch;
    logic        security_cpu_perf_btb_miss;

    typedef enum logic [0:0] {
        SECURITY_CPU_I_IDLE = 1'b0,
        SECURITY_CPU_I_RESP = 1'b1
    } security_cpu_i_state_e;
    security_cpu_i_state_e security_cpu_i_state;

    typedef enum logic [1:0] {
        SECURITY_CPU_D_IDLE  = 2'b00,
        SECURITY_CPU_D_RRESP = 2'b01,
        SECURITY_CPU_D_WDATA = 2'b10,
        SECURITY_CPU_D_BRESP = 2'b11
    } security_cpu_d_state_e;
    security_cpu_d_state_e security_cpu_d_state;

    logic [31:0] security_cpu_i_addr_hold;
    logic [31:0] security_cpu_d_addr_hold;

    // Default configuration
    initial begin
        pmp_base[0] = 32'h0000_0000; pmp_mask[0] = 32'h0FFF_FFFF; pmp_cfg[0] = 4'b1111;
        pmp_base[1] = 32'h8000_0000; pmp_mask[1] = 32'h0FFF_FFFF; pmp_cfg[1] = 4'b1011;
        pmp_base[2] = 32'h9000_0000; pmp_mask[2] = 32'h0FFF_FFFF; pmp_cfg[2] = 4'b1101;
        for (int i = 3; i < NUM_REGIONS; i++) begin
            pmp_base[i] = 32'h0;
            pmp_mask[i] = 32'h0;
            pmp_cfg[i] = 4'h0;
        end
        security_cpu_enable = 1'b0;
        security_cpu_seen_commit = 1'b0;
        security_cpu_status_reg = 32'h0;
        security_cpu_heartbeat = 32'h0;
        security_cpu_scan_count = 32'h0;
        security_cpu_last_region0_base = 32'h0;
        security_cpu_last_region0_cfg = 4'h0;
        security_cpu_last_region3_base = 32'h0;
        security_cpu_last_region3_cfg = 4'h0;
        security_cpu_soft_reset = 1'b0;
        security_cpu_i_state = SECURITY_CPU_I_IDLE;
        security_cpu_d_state = SECURITY_CPU_D_IDLE;
        security_cpu_i_addr_hold = 32'h0;
        security_cpu_d_addr_hold = 32'h0;
        for (int i = 0; i < SECURITY_CPU_IMEM_WORDS; i++) begin
            security_cpu_imem[i] = 32'h0000_0013; // nop
        end
        for (int i = 0; i < SECURITY_CPU_DMEM_BYTES; i++) begin
            security_cpu_dmem[i] = 8'h00;
        end
        if (ENABLE_SECURITY_CPU)
            $readmemh(SECURITY_CPU_PROGRAM, security_cpu_imem);
    end

    // Config register access
    logic [7:0] rd_reg_addr;
    logic [2:0] rd_region_idx;
    logic [1:0] rd_reg_offset;
    logic [7:0] wr_reg_addr;
    logic [2:0] wr_region_idx;
    logic [1:0] wr_reg_offset;

    assign rd_reg_addr   = cfg_araddr[7:0];
    assign rd_region_idx = rd_reg_addr[6:4];
    assign rd_reg_offset = rd_reg_addr[3:2];
    assign wr_reg_addr   = cfg_awaddr[7:0];
    assign wr_region_idx = wr_reg_addr[6:4];
    assign wr_reg_offset = wr_reg_addr[3:2];

    function automatic logic security_cpu_is_mmio(input logic [31:0] addr);
        begin
            security_cpu_is_mmio = ((addr & SECURITY_CPU_MMIO_MASK) == SECURITY_CPU_MMIO_BASE);
        end
    endfunction

    function automatic [31:0] security_cpu_mmio_read32(input logic [31:0] addr);
        begin
            case (addr[5:0])
                6'h00: security_cpu_mmio_read32 = pmp_base[0];
                6'h04: security_cpu_mmio_read32 = {28'h0, pmp_cfg[0]};
                6'h08: security_cpu_mmio_read32 = pmp_base[3];
                6'h0C: security_cpu_mmio_read32 = {28'h0, pmp_cfg[3]};
                6'h10: security_cpu_mmio_read32 = security_cpu_heartbeat;
                6'h14: security_cpu_mmio_read32 = security_cpu_status_reg;
                6'h18: security_cpu_mmio_read32 = security_cpu_last_region0_base;
                6'h1C: security_cpu_mmio_read32 = {28'h0, security_cpu_last_region0_cfg};
                6'h20: security_cpu_mmio_read32 = security_cpu_last_region3_base;
                6'h24: security_cpu_mmio_read32 = {28'h0, security_cpu_last_region3_cfg};
                6'h28: security_cpu_mmio_read32 = security_cpu_scan_count;
                default: security_cpu_mmio_read32 = 32'h0;
            endcase
        end
    endfunction

    function automatic [63:0] security_cpu_dmem_read64(input logic [31:0] addr);
        automatic int byte_idx;
        logic [63:0] data;
        begin
            byte_idx = int'(addr);
            data = 64'h0;
            for (int i = 0; i < 8; i++) begin
                if ((byte_idx + i) < SECURITY_CPU_DMEM_BYTES)
                    data[i*8 +: 8] = security_cpu_dmem[byte_idx + i];
            end
            security_cpu_dmem_read64 = data;
        end
    endfunction

    wire security_cpu_running = security_cpu_enable && security_cpu_seen_commit;
    wire security_cpu_done = (security_cpu_scan_count != 32'h0);
    wire [31:0] security_cpu_pc = security_cpu_debug_pc;

    riscv32i_cpu #(
        .RESET_VECTOR(32'h0000_0000),
        .ENABLE_ICACHE(0),
        .ENABLE_DCACHE(0)
    ) u_security_cpu (
        .clk(clk),
        .rst_n(rst_n && ENABLE_SECURITY_CPU && security_cpu_enable && !security_cpu_soft_reset),
        .i_axi_araddr(security_cpu_i_axi_araddr),
        .i_axi_arprot(security_cpu_i_axi_arprot),
        .i_axi_arvalid(security_cpu_i_axi_arvalid),
        .i_axi_arready(security_cpu_i_axi_arready),
        .i_axi_rdata(security_cpu_i_axi_rdata),
        .i_axi_rresp(security_cpu_i_axi_rresp),
        .i_axi_rvalid(security_cpu_i_axi_rvalid),
        .i_axi_rready(security_cpu_i_axi_rready),
        .d_axi_araddr(security_cpu_d_axi_araddr),
        .d_axi_arprot(security_cpu_d_axi_arprot),
        .d_axi_arvalid(security_cpu_d_axi_arvalid),
        .d_axi_arready(security_cpu_d_axi_arready),
        .d_axi_rdata(security_cpu_d_axi_rdata),
        .d_axi_rresp(security_cpu_d_axi_rresp),
        .d_axi_rvalid(security_cpu_d_axi_rvalid),
        .d_axi_rready(security_cpu_d_axi_rready),
        .d_axi_awaddr(security_cpu_d_axi_awaddr),
        .d_axi_awprot(security_cpu_d_axi_awprot),
        .d_axi_awvalid(security_cpu_d_axi_awvalid),
        .d_axi_awready(security_cpu_d_axi_awready),
        .d_axi_wdata(security_cpu_d_axi_wdata),
        .d_axi_wstrb(security_cpu_d_axi_wstrb),
        .d_axi_wvalid(security_cpu_d_axi_wvalid),
        .d_axi_wready(security_cpu_d_axi_wready),
        .d_axi_bresp(security_cpu_d_axi_bresp),
        .d_axi_bvalid(security_cpu_d_axi_bvalid),
        .d_axi_bready(security_cpu_d_axi_bready),
        .inst_addr_misaligned(security_cpu_inst_addr_misaligned),
        .illegal_inst(security_cpu_illegal_inst),
        .load_addr_misaligned(security_cpu_load_addr_misaligned),
        .store_addr_misaligned(security_cpu_store_addr_misaligned),
        .ecall_exception(security_cpu_ecall_exception),
        .ebreak_exception(security_cpu_ebreak_exception),
        .debug_pc(security_cpu_debug_pc),
        .debug_inst(security_cpu_debug_inst),
        .wb_inst_commit(security_cpu_wb_inst_commit),
        .perf_icache_stall(security_cpu_perf_icache_stall),
        .perf_dcache_stall(security_cpu_perf_dcache_stall),
        .perf_data_stall(security_cpu_perf_data_stall),
        .perf_ctrl_flush(security_cpu_perf_ctrl_flush),
        .perf_muldiv_stall(security_cpu_perf_muldiv_stall),
        .perf_branch(security_cpu_perf_branch),
        .perf_btb_miss(security_cpu_perf_btb_miss)
    );

    // Read path is intentionally zero-wait-state so it can be exposed on the
    // node-local MMIO fabric that expects same-cycle acknowledgements.
    always_comb begin
        case (rd_reg_addr)
            SECURITY_CPU_ID_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? SECURITY_CPU_ID_VALUE : 32'h0;
            SECURITY_CPU_CTRL_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? {29'h0, 2'b00, security_cpu_enable} : 32'h0;
            SECURITY_CPU_STATUS_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? {28'h0,
                                                  security_cpu_done,
                                                  security_cpu_running,
                                                  security_cpu_enable,
                                                  1'b1} : 32'h0;
            SECURITY_CPU_PC_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? security_cpu_pc : 32'h0;
            SECURITY_CPU_HEART_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? security_cpu_heartbeat : 32'h0;
            SECURITY_CPU_SCAN_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? security_cpu_scan_count : 32'h0;
            SECURITY_CPU_R0_BASE_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? security_cpu_last_region0_base : 32'h0;
            SECURITY_CPU_R0_CFG_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? {28'h0, security_cpu_last_region0_cfg} : 32'h0;
            SECURITY_CPU_R3_BASE_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? security_cpu_last_region3_base : 32'h0;
            SECURITY_CPU_R3_CFG_OFF:
                cfg_rdata = ENABLE_SECURITY_CPU ? {28'h0, security_cpu_last_region3_cfg} : 32'h0;
            default: begin
                case (rd_reg_offset)
                    2'h0: cfg_rdata = pmp_base[rd_region_idx];
                    2'h1: cfg_rdata = pmp_mask[rd_region_idx];
                    2'h2: cfg_rdata = {28'h0, pmp_cfg[rd_region_idx]};
                    default: cfg_rdata = 32'h0;
                endcase
            end
        endcase
    end

    assign cfg_arready = 1'b1;
    assign cfg_rvalid  = cfg_arvalid;

    // Write path remains sequential for state updates, but the response itself
    // is also zero-wait-state to match the simple MMIO bridge.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            security_cpu_enable <= 1'b0;
            security_cpu_seen_commit <= 1'b0;
            security_cpu_status_reg <= 32'h0;
            security_cpu_heartbeat <= 32'h0;
            security_cpu_scan_count <= 32'h0;
            security_cpu_last_region0_base <= 32'h0;
            security_cpu_last_region0_cfg <= 4'h0;
            security_cpu_last_region3_base <= 32'h0;
            security_cpu_last_region3_cfg <= 4'h0;
            security_cpu_soft_reset <= 1'b0;
            security_cpu_i_state <= SECURITY_CPU_I_IDLE;
            security_cpu_d_state <= SECURITY_CPU_D_IDLE;
            security_cpu_i_addr_hold <= 32'h0;
            security_cpu_d_addr_hold <= 32'h0;
        end else begin
            security_cpu_soft_reset <= 1'b0;

            if (cfg_awvalid && cfg_wvalid) begin
                if (ENABLE_SECURITY_CPU && (wr_reg_addr == SECURITY_CPU_CTRL_OFF)) begin
                    security_cpu_enable <= cfg_wdata[0];
                    security_cpu_soft_reset <= cfg_wdata[1];

                    if (!cfg_wdata[0] || cfg_wdata[1]) begin
                        security_cpu_seen_commit <= 1'b0;
                        security_cpu_status_reg <= 32'h0;
                        security_cpu_heartbeat <= 32'h0;
                        security_cpu_scan_count <= 32'h0;
                        security_cpu_last_region0_base <= 32'h0;
                        security_cpu_last_region0_cfg <= 4'h0;
                        security_cpu_last_region3_base <= 32'h0;
                        security_cpu_last_region3_cfg <= 4'h0;
                        security_cpu_i_state <= SECURITY_CPU_I_IDLE;
                        security_cpu_d_state <= SECURITY_CPU_D_IDLE;
                    end else if (cfg_wdata[2]) begin
                        security_cpu_heartbeat <= 32'h0;
                    end
                end else if (!pmp_cfg[wr_region_idx][3]) begin  // Check LOCK bit
                    case (wr_reg_offset)
                        2'h0: pmp_base[wr_region_idx] <= cfg_wdata;
                        2'h1: pmp_mask[wr_region_idx] <= cfg_wdata;
                        2'h2: pmp_cfg[wr_region_idx] <= cfg_wdata[3:0];
                        default: ;
                    endcase
                end
            end

            if (ENABLE_SECURITY_CPU && security_cpu_enable && security_cpu_wb_inst_commit)
                security_cpu_seen_commit <= 1'b1;

            if (!ENABLE_SECURITY_CPU || !security_cpu_enable) begin
                security_cpu_i_state <= SECURITY_CPU_I_IDLE;
                security_cpu_d_state <= SECURITY_CPU_D_IDLE;
            end else begin
                case (security_cpu_i_state)
                    SECURITY_CPU_I_IDLE: begin
                        if (security_cpu_i_axi_arvalid && security_cpu_i_axi_arready) begin
                            security_cpu_i_addr_hold <= security_cpu_i_axi_araddr;
                            security_cpu_i_state <= SECURITY_CPU_I_RESP;
                        end
                    end
                    SECURITY_CPU_I_RESP: begin
                        if (security_cpu_i_axi_rvalid && security_cpu_i_axi_rready)
                            security_cpu_i_state <= SECURITY_CPU_I_IDLE;
                    end
                    default: security_cpu_i_state <= SECURITY_CPU_I_IDLE;
                endcase

                case (security_cpu_d_state)
                    SECURITY_CPU_D_IDLE: begin
                        if (security_cpu_d_axi_arvalid && security_cpu_d_axi_arready) begin
                            security_cpu_d_addr_hold <= security_cpu_d_axi_araddr;
                            security_cpu_d_state <= SECURITY_CPU_D_RRESP;
                        end else if (security_cpu_d_axi_awvalid && security_cpu_d_axi_awready) begin
                            security_cpu_d_addr_hold <= security_cpu_d_axi_awaddr;
                            security_cpu_d_state <= SECURITY_CPU_D_WDATA;
                        end
                    end

                    SECURITY_CPU_D_RRESP: begin
                        if (security_cpu_d_axi_rvalid && security_cpu_d_axi_rready)
                            security_cpu_d_state <= SECURITY_CPU_D_IDLE;
                    end

                    SECURITY_CPU_D_WDATA: begin
                        if (security_cpu_d_axi_wvalid && security_cpu_d_axi_wready) begin
                            if (security_cpu_is_mmio(security_cpu_d_addr_hold)) begin
                                case (security_cpu_d_addr_hold[5:0])
                                    6'h10: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_heartbeat <= security_cpu_d_axi_wdata[31:0];
                                    6'h14: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_status_reg <= security_cpu_d_axi_wdata[31:0];
                                    6'h18: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_last_region0_base <= security_cpu_d_axi_wdata[31:0];
                                    6'h1C: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_last_region0_cfg <= security_cpu_d_axi_wdata[3:0];
                                    6'h20: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_last_region3_base <= security_cpu_d_axi_wdata[31:0];
                                    6'h24: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_last_region3_cfg <= security_cpu_d_axi_wdata[3:0];
                                    6'h28: if (|security_cpu_d_axi_wstrb[3:0])
                                               security_cpu_scan_count <= security_cpu_d_axi_wdata[31:0];
                                    default: ;
                                endcase
                            end else begin
                                for (int i = 0; i < 8; i++) begin
                                    if (security_cpu_d_axi_wstrb[i] &&
                                        ((int'(security_cpu_d_addr_hold) + i) < SECURITY_CPU_DMEM_BYTES))
                                        security_cpu_dmem[int'(security_cpu_d_addr_hold) + i] <=
                                            security_cpu_d_axi_wdata[i*8 +: 8];
                                end
                            end
                            security_cpu_d_state <= SECURITY_CPU_D_BRESP;
                        end
                    end

                    SECURITY_CPU_D_BRESP: begin
                        if (security_cpu_d_axi_bvalid && security_cpu_d_axi_bready)
                            security_cpu_d_state <= SECURITY_CPU_D_IDLE;
                    end

                    default: security_cpu_d_state <= SECURITY_CPU_D_IDLE;
                endcase
            end
        end
    end

    assign cfg_awready = 1'b1;
    assign cfg_wready  = 1'b1;
    assign cfg_bvalid  = cfg_awvalid && cfg_wvalid;

    assign security_cpu_i_axi_arready = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_i_state == SECURITY_CPU_I_IDLE);
    assign security_cpu_i_axi_rvalid  = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_i_state == SECURITY_CPU_I_RESP);
    assign security_cpu_i_axi_rresp   = 2'b00;

    always_comb begin
        automatic int word_idx;
        security_cpu_i_axi_rdata = 128'h0;
        word_idx = int'(security_cpu_i_addr_hold[31:2]);
        if ((word_idx + 0) < SECURITY_CPU_IMEM_WORDS)
            security_cpu_i_axi_rdata[31:0] = security_cpu_imem[word_idx + 0];
        if ((word_idx + 1) < SECURITY_CPU_IMEM_WORDS)
            security_cpu_i_axi_rdata[63:32] = security_cpu_imem[word_idx + 1];
    end

    assign security_cpu_d_axi_arready = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_d_state == SECURITY_CPU_D_IDLE);
    assign security_cpu_d_axi_rvalid  = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_d_state == SECURITY_CPU_D_RRESP);
    assign security_cpu_d_axi_rresp   = 2'b00;
    assign security_cpu_d_axi_awready = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_d_state == SECURITY_CPU_D_IDLE);
    assign security_cpu_d_axi_wready  = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_d_state == SECURITY_CPU_D_WDATA);
    assign security_cpu_d_axi_bvalid  = ENABLE_SECURITY_CPU && security_cpu_enable &&
                                        (security_cpu_d_state == SECURITY_CPU_D_BRESP);
    assign security_cpu_d_axi_bresp   = 2'b00;

    always_comb begin
        security_cpu_d_axi_rdata = 128'h0;
        if (security_cpu_is_mmio(security_cpu_d_addr_hold))
            security_cpu_d_axi_rdata[31:0] = security_cpu_mmio_read32(security_cpu_d_addr_hold);
        else
            security_cpu_d_axi_rdata[63:0] = security_cpu_dmem_read64(security_cpu_d_addr_hold);
    end

    // NoC data path - PMP check
    logic req_we, req_valid;
    logic [31:0] req_addr;
    logic [7:0] req_src;
    logic [110:0] req_payload;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_valid <= 1'b0;
            req_we <= 1'b0;
            req_addr <= 32'h0;
            req_src <= 8'h0;
            req_payload <= '0;
        end else if (noc_rx.valid && state == IDLE) begin
            req_valid <= 1'b1;
            req_we <= noc_rx.flit.payload[109];
            req_addr <= noc_rx.flit.payload[108:77];
            req_src <= noc_rx.flit.src_addr;
            req_payload <= noc_rx.flit.payload;
        end else if ((state == FORWARD && noc_rx.valid) || (state == DENY)) begin
            req_valid <= 1'b0;
        end
    end

    // PMP check function
    function automatic logic pmp_check(logic [31:0] addr, logic we);
        for (int i = 0; i < NUM_REGIONS; i++) begin
            if ((addr & ~pmp_mask[i]) == (pmp_base[i] & ~pmp_mask[i])) begin
                return we ? pmp_cfg[i][1] : pmp_cfg[i][0];
            end
        end
        return 1'b0;
    endfunction

    logic access_ok;
    assign access_ok = pmp_check(req_addr, req_we);

    typedef enum logic [1:0] {IDLE, CHECK, FORWARD, DENY} state_e;
    state_e state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else case (state)
            IDLE: if (req_valid) state <= CHECK;
            CHECK: state <= access_ok ? FORWARD : DENY;
            FORWARD: if (noc_rx.valid) state <= IDLE;
            DENY: state <= IDLE;
        endcase
    end

    // NoC TX
    always_comb begin
        noc_tx.valid = 1'b0;
        noc_tx.flit.flit_type = FLIT_SINGLE;
        noc_tx.flit.src_addr = NODE_ID;
        noc_tx.flit.dst_addr = 8'h0;
        noc_tx.flit.payload = '0;
        noc_tx.vc_id = 2'b01;

        if (state == FORWARD) begin
            if (!noc_rx.valid) begin
                noc_tx.valid = 1'b1;
                noc_tx.flit.dst_addr = MEM_NODE_ID;
                noc_tx.flit.payload = req_payload;
            end else begin
                noc_tx.valid = 1'b1;
                noc_tx.flit.dst_addr = req_src;
                noc_tx.flit.payload = noc_rx.flit.payload;
            end
        end else if (state == DENY) begin
            noc_tx.valid = 1'b1;
            noc_tx.flit.dst_addr = req_src;
            noc_tx.flit.payload[40:9] = 32'hDEAD_BEEF;
        end
    end

    assign noc_rx_bwd.credit = 2'b11;

endmodule
`endif
