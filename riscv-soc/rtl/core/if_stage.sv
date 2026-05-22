// ============================================================================
// Instruction Fetch (IF) Stage
// ============================================================================
// Description: Fetches instructions via a simple req/ack interface.
//              Supports one in-flight fetch plus one skid-buffered response.
// ============================================================================

module if_stage #(
    parameter RESET_VECTOR = 32'h0000_0000
) (
    input  logic        clk,
    input  logic        rst_n,

    // Pipeline control
    input  logic        stall_if,
    input  logic        stall_id,
    input  logic        flush_if,

    // Branch/jump inputs from EX stage
    input  logic        branch_taken,
    input  logic [31:0] branch_target,
    input  logic        jump,
    input  logic [31:0] jump_target,

    // Instruction fetch req/ack interface
    output logic        i_req,
    output logic [31:0] i_addr,
    input  logic [31:0] i_rdata,
    input  logic        i_ack,

    // Outputs to IF/ID pipeline register
    output logic [31:0] pc_if,
    output logic [31:0] pc_plus_4_if,
    output logic [31:0] instruction_if,
    output logic        if_valid,
    output logic        if_pred_taken,      // Prediction result of current instruction
    output logic [31:0] if_pred_target,     // Predicted target of current instruction

    // BTB update signals (from EX stage, to be passed to BTB instance)
    input  logic [31:0] btb_ex_pc,
    input  logic        btb_ex_is_branch,
    input  logic        btb_ex_taken,
    input  logic [31:0] btb_ex_target,
    input  logic        btb_ex_valid,

    // Exception output
    output logic        inst_addr_misaligned
);

    localparam logic [31:0] IF_INST_NOP = 32'h0000_0013;

    // ========================================================================
    // Branch prediction signals
    // ========================================================================
    logic        btb_fetch_pred_taken;
    logic [31:0] btb_fetch_pred_target;
    logic        btb_fetch_pred_valid;
    logic        btb_curr_pred_taken;
    logic [31:0] btb_curr_pred_target;
    logic        btb_curr_pred_valid;

`ifdef USE_GSHARE
    // ========================================================================
    // Gshare direction predictor + Basic BTB (target cache)
    // ========================================================================
    logic gs_fetch_pred_taken;

    basic_btb #(
        .BTB_ENTRIES(16)
    ) u_btb (
        .clk(clk), .rst_n(rst_n),
        .fetch_pc(pc_reg),
        .fetch_pred_target(btb_fetch_pred_target),
        .fetch_pred_valid(btb_fetch_pred_valid),
        .curr_pc(current_pc),
        .curr_pred_target(btb_curr_pred_target),
        .curr_pred_valid(btb_curr_pred_valid),
        .ex_pc(btb_ex_pc),
        .ex_is_branch(btb_ex_is_branch),
        .ex_actual_taken(btb_ex_taken),
        .ex_actual_target(btb_ex_target),
        .ex_valid(btb_ex_valid)
    );

    gshare #(
        .GHR_WIDTH(14), .GHT_ENTRIES(64)
    ) u_gshare (
        .clk(clk), .rst_n(rst_n),
        .fetch_pc(pc_reg),
        .fetch_pred_taken(gs_fetch_pred_taken),
        .curr_pc(current_pc),
        .curr_pred_taken(),
        .ex_pc(btb_ex_pc),
        .ex_is_branch(btb_ex_is_branch),
        .ex_actual_taken(btb_ex_taken),
        .ex_valid(btb_ex_valid)
    );

    // Fetch-time combined prediction (used for PC redirect)
    assign btb_fetch_pred_taken = btb_fetch_pred_valid && gs_fetch_pred_taken;

    // Save fetch-time gshare prediction alongside request, so the
    // prediction sent to EX matches what the fetch actually did.
    logic req_gs_pred;      // prediction for in-flight request
    logic pred_taken_reg;   // prediction for instruction in output reg
    logic skid_pred_taken;  // prediction for skid-buffered instruction

    assign btb_curr_pred_taken = pred_taken_reg;
`else
    // ========================================================================
    // Branch Target Buffer (BTB) Instance
    // ========================================================================
    btb #(
        .BTB_ENTRIES(128)
    ) u_btb (
        .clk(clk),
        .rst_n(rst_n),
        // Fetch PC based prediction (used for PC redirect in IF stage)
        .fetch_pc(pc_reg),
        .fetch_pred_taken(btb_fetch_pred_taken),
        .fetch_pred_target(btb_fetch_pred_target),
        .fetch_pred_valid(btb_fetch_pred_valid),
        // Current PC based prediction (for instruction entering ID)
        .curr_pc(current_pc),
        .curr_pred_taken(btb_curr_pred_taken),
        .curr_pred_target(btb_curr_pred_target),
        .curr_pred_valid(btb_curr_pred_valid),
        // Update port: from EX stage (passed through from CPU top level)
        .ex_pc(btb_ex_pc),
        .ex_is_branch(btb_ex_is_branch),
        .ex_actual_taken(btb_ex_taken),
        .ex_actual_target(btb_ex_target),
        .ex_valid(btb_ex_valid)
    );
`endif

    // ========================================================================
    // Internal state
    // ========================================================================
    logic [31:0] pc_reg;

    // In-flight request tracking (single outstanding request)
    logic        req_pending;
    logic [31:0] req_addr_reg;

    logic [31:0] instruction_reg;
    logic [31:0] current_pc;
    logic        valid_reg;

    // Skid buffer for handling ID-stage backpressure
    logic [31:0] skid_inst;
    logic [31:0] skid_pc;
    logic        skid_valid;
    logic        skid_has_data;

    // Keep these names for existing Verilator diagnostics in tb_main.cpp
    logic [2:0] pending_discard;  // 0/1 in this implementation
    logic [2:0] fifo_count;
    logic       r_fire;

    logic       redirect;
    logic       discard_this_ack;
    logic       will_buffer_ack;
    logic       can_issue_req;

    assign redirect         = flush_if || branch_taken || jump;
    assign r_fire           = req_pending && i_ack;
    assign discard_this_ack = (pending_discard != 3'd0) || redirect;
    assign will_buffer_ack  = r_fire && !discard_this_ack && stall_id && !skid_has_data;

    // Allow issuing while ID stalls only when skid is still empty.
    assign can_issue_req = !stall_if && !flush_if && !branch_taken && !jump &&
                           (!stall_id || !(skid_has_data || will_buffer_ack));

    // ========================================================================
    // PC / request / response management
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        logic [31:0] pc_work;
        logic        req_pending_work;
        logic [31:0] req_addr_work;
        logic [2:0]  pending_discard_work;
        logic [31:0] instruction_work;
        logic [31:0] current_pc_work;
        logic        valid_work;
        logic [31:0] skid_inst_work;
        logic [31:0] skid_pc_work;
        logic        skid_valid_work;
        logic        skid_has_data_work;

        if (!rst_n) begin
            pc_reg           <= RESET_VECTOR;
            req_pending      <= 1'b0;
            req_addr_reg     <= 32'h0;
            pending_discard  <= 3'd0;

            instruction_reg  <= IF_INST_NOP;
            current_pc       <= 32'h0;
            valid_reg        <= 1'b0;

            skid_inst        <= 32'h0;
            skid_pc          <= 32'h0;
            skid_valid       <= 1'b0;
            skid_has_data    <= 1'b0;
        end else begin
            pc_work            = pc_reg;
            req_pending_work   = req_pending;
            req_addr_work      = req_addr_reg;
            pending_discard_work = pending_discard;

            instruction_work   = instruction_reg;
            current_pc_work    = current_pc;
            valid_work         = valid_reg;

            skid_inst_work     = skid_inst;
            skid_pc_work       = skid_pc;
            skid_valid_work    = skid_valid;
            skid_has_data_work = skid_has_data;

            // Redirect updates fetch PC and invalidates buffered stale instruction.
            if (jump) begin
                pc_work = jump_target;
            end else if (branch_taken) begin
                pc_work = branch_target;
            end
            // Note: BTB-based redirect is handled in request scheduler

            if (redirect) begin
                skid_has_data_work = 1'b0;
                valid_work = 1'b0;
            end

            // Flush only clears IF visible payload, not PC.
            if (flush_if) begin
                instruction_work = IF_INST_NOP;
                current_pc_work  = 32'h0;
                valid_work       = 1'b0;
                skid_has_data_work = 1'b0;
            end else begin
                if (!stall_id) begin
                    if (skid_has_data_work) begin
                        instruction_work   = skid_inst_work;
                        current_pc_work    = skid_pc_work;
                        valid_work         = skid_valid_work;
                        skid_has_data_work = 1'b0;
                    end else if (r_fire && !discard_this_ack) begin
                        instruction_work = i_rdata;
                        current_pc_work  = req_addr_reg;
                        valid_work       = 1'b1;
                    end else begin
                        // No new accepted instruction this cycle.
                        valid_work = 1'b0;
                    end
                end else begin
                    // ID is stalled: cache one arriving response in skid buffer.
                    if (r_fire && !discard_this_ack && !skid_has_data_work) begin
                        skid_inst_work     = i_rdata;
                        skid_pc_work       = req_addr_reg;
                        skid_valid_work    = 1'b1;
                        skid_has_data_work = 1'b1;
                    end
                end
            end

            // Track stale response discard after control redirection.
            if (redirect && req_pending) begin
                if (r_fire)
                    pending_discard_work = 3'd0;
                else
                    pending_discard_work = 3'd1;
            end else if (r_fire && (pending_discard != 3'd0)) begin
                pending_discard_work = 3'd0;
            end

            // Request scheduler: keep at most one in-flight request.
            if (req_pending_work) begin
                if (r_fire) begin
                    req_pending_work = 1'b0;
                    if (can_issue_req) begin
                        req_pending_work = 1'b1;
                        req_addr_work    = pc_work;
                        // BTB-based PC redirect: if BTB predicts current fetch_pc as taken,
                        // next request goes to predicted target instead of pc_work+4
                        if (btb_fetch_pred_taken && btb_fetch_pred_valid)
                            pc_work = btb_fetch_pred_target;
                        else
                            pc_work = pc_work + 32'h4;
                    end
                end
            end else if (can_issue_req) begin
                req_pending_work = 1'b1;
                req_addr_work    = pc_work;
                // BTB-based PC redirect
                if (btb_fetch_pred_taken && btb_fetch_pred_valid)
                    pc_work = btb_fetch_pred_target;
                else
                    pc_work = pc_work + 32'h4;
            end

            pc_reg            <= pc_work;
            req_pending       <= req_pending_work;
            req_addr_reg      <= req_addr_work;
            pending_discard   <= pending_discard_work;

            instruction_reg   <= instruction_work;
            current_pc        <= current_pc_work;
            valid_reg         <= valid_work;

            skid_inst         <= skid_inst_work;
            skid_pc           <= skid_pc_work;
            skid_valid        <= skid_valid_work;
            skid_has_data     <= skid_has_data_work;
        end
    end

`ifdef USE_GSHARE
    // ========================================================================
    // Gshare: latch fetch-time prediction and carry through req/skid pipeline
    // ========================================================================
    wire gs_req_issued = can_issue_req && (!req_pending || i_ack);
    wire gs_resp_valid = r_fire && !discard_this_ack;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_gs_pred     <= 1'b0;
            pred_taken_reg  <= 1'b0;
            skid_pred_taken <= 1'b0;
        end else begin
            if (gs_req_issued)
                req_gs_pred <= btb_fetch_pred_taken;

            if (flush_if || redirect) begin
                pred_taken_reg  <= 1'b0;
                skid_pred_taken <= 1'b0;
            end else if (!stall_id) begin
                if (skid_has_data)
                    pred_taken_reg <= skid_pred_taken;
                else if (gs_resp_valid)
                    pred_taken_reg <= req_gs_pred;
                else
                    pred_taken_reg <= 1'b0;
                if (skid_has_data)
                    skid_pred_taken <= 1'b0;
            end else if (gs_resp_valid && !skid_has_data) begin
                skid_pred_taken <= req_gs_pred;
            end
        end
    end
`endif
    assign i_req = req_pending;
    assign i_addr = req_addr_reg;

    assign fifo_count = {1'b0, req_pending, skid_has_data};

    assign inst_addr_misaligned = (req_addr_reg[1:0] != 2'b00);

    assign pc_if          = current_pc;
    assign pc_plus_4_if   = current_pc + 32'h4;
    assign instruction_if = instruction_reg;
    assign if_valid       = valid_reg && !flush_if;

    // BTB prediction outputs: based on current_pc (instruction entering ID stage)
    // Only output prediction if BTB has valid entry for this instruction
    assign if_pred_taken  = btb_curr_pred_valid && btb_curr_pred_taken;
    assign if_pred_target = btb_curr_pred_target;

endmodule
