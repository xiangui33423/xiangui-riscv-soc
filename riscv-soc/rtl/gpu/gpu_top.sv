// GPU Top Module - RISC-V GPGPU with NoC interface
module gpu_top
    import noc_pkg::*;
    import gpu_pkg::*;
#(
    parameter logic [7:0] NODE_ID = 8'h22
)(
    input  logic clk,
    input  logic rst_n,

    // NoC interface
    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd,

    // Optional direct control interface (used by MMIO / integration glue)
    input  logic        direct_ctrl_en,
    input  gpu_cmd_e    direct_cmd,
    input  logic [31:0] direct_cmd_data,
    input  logic        direct_cmd_valid,
    output logic [31:0] direct_status_data,
    output logic        direct_gpu_busy,

    // Coherent global-memory master
    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready,

    // CPU cache invalidate on GPU writes
    output logic         cache_inv_valid,
    output logic [63:0]  cache_inv_addr,
    input  logic         cache_inv_ready
);

    // Command interface
    logic [3:0]  noc_cmd;
    logic [31:0] noc_cmd_data;
    logic        noc_cmd_valid;
    gpu_cmd_e    cmd;
    logic [31:0] cmd_data;
    logic        cmd_valid;
    logic [31:0] status_data;
    logic        gpu_busy;

    // Program memory
    logic [31:0] prog_mem [256];
    logic [7:0]  prog_size;
    logic [15:0] pc;

    // Core control
    logic [NUM_CORES-1:0] core_enable;
    logic [NUM_CORES-1:0] core_done;
    logic [31:0] inst;
    logic        inst_valid;

    // Register files (one per core)
    logic [31:0] rf_rs1_data [NUM_CORES];
    logic [31:0] rf_rs2_data [NUM_CORES];
    logic [4:0]  rf_rd_addr  [NUM_CORES];
    logic [31:0] rf_rd_data  [NUM_CORES];
    logic        rf_rd_we    [NUM_CORES];

    // Shared memory
    logic [11:0] sh_addr     [NUM_CORES];
    logic [31:0] sh_wdata    [NUM_CORES];
    logic        sh_we       [NUM_CORES];
    logic [31:0] sh_rdata    [NUM_CORES];

    // Global memory
    logic [31:0] gl_addr     [NUM_CORES];
    logic [31:0] gl_wdata    [NUM_CORES];
    logic        gl_we       [NUM_CORES];
    logic [31:0] gl_rdata    [NUM_CORES];
    logic        gl_req      [NUM_CORES];
    logic        gl_ack      [NUM_CORES];

    logic [31:0] cfg_reg_data;
    logic [4:0]  cfg_reg_addr;
    logic        cfg_reg_we;
    logic [31:0] arg_shadow;

    // Barrier
    logic [NUM_CORES-1:0] barrier_req;
    logic barrier_ack;

    logic global_mem_op;
    logic barrier_inst;

    logic [31:0] gmem_addr_q;
    logic [31:0] gmem_wdata_q;
    logic        gmem_we_q;
    logic [31:0] gmem_rdata_q;
    logic        gmem_ack_q;
    logic [31:0] gmem_inv_addr_q;
    logic [127:0] gmem_wdata_line;
    logic [15:0]  gmem_wstrb_line;

    typedef enum logic [2:0] {
        GMEM_IDLE,
        GMEM_R_REQ,
        GMEM_R_WAIT,
        GMEM_W_AW,
        GMEM_W_W,
        GMEM_W_B,
        GMEM_INV
    } gmem_state_t;

    gmem_state_t gmem_state;

    // State machine
    typedef enum logic [2:0] {
        IDLE,
        LOAD_PROG,
        RUNNING,
        DONE
    } state_t;

    state_t state;

    // NoC adapter
    gpu_noc_adapter #(
        .NODE_ID(NODE_ID)
    ) u_noc_adapter (
        .clk(clk),
        .rst_n(rst_n),
        .noc_tx(noc_tx),
        .noc_tx_bwd(noc_tx_bwd),
        .noc_rx(noc_rx),
        .noc_rx_bwd(noc_rx_bwd),
        .cmd(noc_cmd),
        .cmd_data(noc_cmd_data),
        .cmd_valid(noc_cmd_valid),
        .status_data(status_data),
        .gpu_busy(gpu_busy)
    );

    wire use_direct_ctrl = (direct_ctrl_en === 1'b1);

    assign cmd              = use_direct_ctrl ? direct_cmd : gpu_cmd_e'(noc_cmd);
    assign cmd_data         = use_direct_ctrl ? direct_cmd_data : noc_cmd_data;
    assign cmd_valid        = use_direct_ctrl ? direct_cmd_valid : noc_cmd_valid;
    assign direct_status_data = status_data;
    assign direct_gpu_busy    = gpu_busy;
    assign global_mem_op      = gl_req[0];
    assign barrier_inst       = inst_valid && (gpu_opcode_e'(inst[31:26]) == GPU_BARRIER);

    // Control FSM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            pc <= 16'h0;
            prog_size <= 8'h0;
            core_enable <= '0;
            gpu_busy <= 1'b0;
            arg_shadow <= 32'h0;
            cfg_reg_addr <= 5'h0;
            cfg_reg_data <= 32'h0;
            cfg_reg_we <= 1'b0;
        end else begin
            cfg_reg_we <= 1'b0;

            case (state)
                IDLE: begin
                    if (cmd_valid) begin
                        case (gpu_cmd_e'(cmd))
                            CMD_LOAD_PROG: begin
                                state <= LOAD_PROG;
                                prog_size <= cmd_data[7:0];
                                pc <= 16'h0;
                            end
                            CMD_LAUNCH: begin
                                state <= RUNNING;
                                core_enable <= '1;
                                pc <= 16'h0;
                                gpu_busy <= 1'b1;
                            end
                            CMD_SET_ARGS: begin
                                arg_shadow <= cmd_data;
                            end
                            CMD_WRITE_REG: begin
                                cfg_reg_addr <= cmd_data[4:0];
                                cfg_reg_data <= arg_shadow;
                                cfg_reg_we <= 1'b1;
                            end
                            default: ;
                        endcase
                    end
                end

                LOAD_PROG: begin
                    if (cmd_valid && cmd == CMD_LOAD_PROG) begin
                        prog_mem[pc[7:0]] <= cmd_data;
                        pc <= pc + 1;
                        if (pc >= ({8'h0, prog_size} - 16'd1)) begin
                            state <= IDLE;
                        end
                    end
                end

                RUNNING: begin
                    if (&core_done) begin
                        state <= DONE;
                        core_enable <= '0;
                    end else if (global_mem_op) begin
                        if (gmem_ack_q)
                            pc <= pc + 1;
                    end else if (barrier_inst) begin
                        if (barrier_ack)
                            pc <= pc + 1;
                    end else begin
                        pc <= pc + 1;
                    end
                end

                DONE: begin
                    gpu_busy <= 1'b0;
                    state <= IDLE;
                end
            endcase
        end
    end

    // Instruction fetch
    assign inst = (pc < {8'h0, prog_size}) ? prog_mem[pc[7:0]] : 32'h0;
    assign inst_valid = (state == RUNNING);

    // Status
    assign status_data = {15'h0, state == IDLE, pc};

    // Shared memory banks (dual-port)
    gpu_shared_mem u_shared_mem_0 (
        .clk(clk),
        .rst_n(rst_n),
        .addr_a(sh_addr[0]),
        .wdata_a(sh_wdata[0]),
        .we_a(sh_we[0]),
        .rdata_a(sh_rdata[0]),
        .addr_b(sh_addr[1]),
        .wdata_b(sh_wdata[1]),
        .we_b(sh_we[1]),
        .rdata_b(sh_rdata[1])
    );

    gpu_shared_mem u_shared_mem_1 (
        .clk(clk),
        .rst_n(rst_n),
        .addr_a(sh_addr[2]),
        .wdata_a(sh_wdata[2]),
        .we_a(sh_we[2]),
        .rdata_a(sh_rdata[2]),
        .addr_b(sh_addr[3]),
        .wdata_b(sh_wdata[3]),
        .we_b(sh_we[3]),
        .rdata_b(sh_rdata[3])
    );

    // Remaining cores share memory banks
    generate
        for (genvar j = 4; j < NUM_CORES; j++) begin : gen_sh_mem_map
            assign sh_rdata[j] = sh_rdata[j % 4];
        end
    endgenerate

    // Barrier unit
    gpu_barrier u_barrier (
        .clk(clk),
        .rst_n(rst_n),
        .barrier_req(barrier_req),
        .barrier_ack(barrier_ack),
        .barrier_reset(state == IDLE)
    );

    always_comb begin
        gmem_wdata_line = 128'h0;
        gmem_wstrb_line = 16'h0;
        case (gmem_addr_q[3:2])
            2'd0: begin
                gmem_wdata_line[31:0] = gmem_wdata_q;
                gmem_wstrb_line = 16'h000f;
            end
            2'd1: begin
                gmem_wdata_line[63:32] = gmem_wdata_q;
                gmem_wstrb_line = 16'h00f0;
            end
            2'd2: begin
                gmem_wdata_line[95:64] = gmem_wdata_q;
                gmem_wstrb_line = 16'h0f00;
            end
            default: begin
                gmem_wdata_line[127:96] = gmem_wdata_q;
                gmem_wstrb_line = 16'hf000;
            end
        endcase
    end

    assign mem_araddr = {32'h0, gmem_addr_q[31:4], 4'b0};
    assign mem_arvalid = (gmem_state == GMEM_R_REQ);
    assign mem_rready = (gmem_state == GMEM_R_WAIT);
    assign mem_awaddr = {32'h0, gmem_addr_q[31:4], 4'b0};
    assign mem_awvalid = (gmem_state == GMEM_W_AW);
    assign mem_wdata = gmem_wdata_line;
    assign mem_wstrb = gmem_wstrb_line;
    assign mem_wvalid = (gmem_state == GMEM_W_W);
    assign mem_bready = (gmem_state == GMEM_W_B);
    assign cache_inv_valid = (gmem_state == GMEM_INV);
    assign cache_inv_addr = {32'h0, gmem_inv_addr_q[31:4], 4'b0};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gmem_state <= GMEM_IDLE;
            gmem_addr_q <= 32'h0;
            gmem_wdata_q <= 32'h0;
            gmem_we_q <= 1'b0;
            gmem_rdata_q <= 32'h0;
            gmem_ack_q <= 1'b0;
            gmem_inv_addr_q <= 32'h0;
        end else begin
            gmem_ack_q <= 1'b0;

            case (gmem_state)
                GMEM_IDLE: begin
                    if ((state == RUNNING) && inst_valid && gl_req[0] && !gmem_ack_q) begin
                        gmem_addr_q <= gl_addr[0];
                        gmem_wdata_q <= gl_wdata[0];
                        gmem_we_q <= gl_we[0];
                        if (gl_we[0])
                            gmem_state <= GMEM_W_AW;
                        else
                            gmem_state <= GMEM_R_REQ;
                    end
                end

                GMEM_R_REQ: begin
                    if (mem_arready)
                        gmem_state <= GMEM_R_WAIT;
                end

                GMEM_R_WAIT: begin
                    if (mem_rvalid) begin
                        case (gmem_addr_q[3:2])
                            2'd0: gmem_rdata_q <= mem_rdata[31:0];
                            2'd1: gmem_rdata_q <= mem_rdata[63:32];
                            2'd2: gmem_rdata_q <= mem_rdata[95:64];
                            default: gmem_rdata_q <= mem_rdata[127:96];
                        endcase
                        gmem_ack_q <= 1'b1;
                        gmem_state <= GMEM_IDLE;
                    end
                end

                GMEM_W_AW: begin
                    if (mem_awready)
                        gmem_state <= GMEM_W_W;
                end

                GMEM_W_W: begin
                    if (mem_wready)
                        gmem_state <= GMEM_W_B;
                end

                GMEM_W_B: begin
                    if (mem_bvalid) begin
                        gmem_inv_addr_q <= gmem_addr_q;
                        gmem_state <= GMEM_INV;
                    end
                end

                GMEM_INV: begin
                    if (cache_inv_ready) begin
                        gmem_ack_q <= 1'b1;
                        gmem_state <= GMEM_IDLE;
                    end
                end

                default: begin
                    gmem_state <= GMEM_IDLE;
                end
            endcase
        end
    end

    generate
        for (genvar k = 0; k < NUM_CORES; k++) begin : gen_gmem_resp
            assign gl_ack[k] = gmem_ack_q;
            assign gl_rdata[k] = gmem_rdata_q;
        end
    endgenerate

    // Generate cores and register files
    genvar i;
    generate
        for (i = 0; i < NUM_CORES; i++) begin : gen_cores
            gpu_regfile #(
                .THREAD_ID(i)
            ) u_regfile (
                .clk(clk),
                .rst_n(rst_n),
                .rs1_addr(inst[20:16]),
                .rs2_addr(inst[15:11]),
                .rs1_data(rf_rs1_data[i]),
                .rs2_data(rf_rs2_data[i]),
                .rd_addr(rf_rd_addr[i]),
                .rd_data(rf_rd_data[i]),
                .rd_we(rf_rd_we[i]),
                .cfg_addr(cfg_reg_addr),
                .cfg_data(cfg_reg_data),
                .cfg_we(cfg_reg_we)
            );

            gpu_core #(
                .CORE_ID(i)
            ) u_core (
                .clk(clk),
                .rst_n(rst_n),
                .enable(core_enable[i]),
                .inst(inst),
                .inst_valid(inst_valid),
                .done(core_done[i]),
                .rs1_data(rf_rs1_data[i]),
                .rs2_data(rf_rs2_data[i]),
                .rd_addr(rf_rd_addr[i]),
                .rd_data(rf_rd_data[i]),
                .rd_we(rf_rd_we[i]),
                .sh_addr(sh_addr[i]),
                .sh_wdata(sh_wdata[i]),
                .sh_we(sh_we[i]),
                .sh_rdata(sh_rdata[i]),
                .gl_addr(gl_addr[i]),
                .gl_wdata(gl_wdata[i]),
                .gl_we(gl_we[i]),
                .gl_rdata(gl_rdata[i]),
                .gl_req(gl_req[i]),
                .gl_ack(gl_ack[i]),
                .barrier_req(barrier_req[i]),
                .barrier_ack(barrier_ack)
            );
        end
    endgenerate

endmodule
