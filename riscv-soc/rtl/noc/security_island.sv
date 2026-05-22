// ============================================================================
// Security Island - NoC Security Gateway
// ============================================================================
// Acts as a transparent proxy between CPU and memory nodes.
// Checks access permissions based on ACL rules.
// Legal requests are forwarded to memory, illegal requests return error.
// ============================================================================
module security_island
    import noc_pkg::*;
#(
    parameter int NODE_ID = 8'h11,
    parameter int MEM_NODE_ID = 8'hF0,
    parameter int NUM_ACL_ENTRIES = 4
)(
    input  logic clk,
    input  logic rst_n,

    output channel_fwd_t noc_tx,
    input  channel_bwd_t noc_tx_bwd,
    input  channel_fwd_t noc_rx,
    output channel_bwd_t noc_rx_bwd
);

    logic [3:0] node_x_id, node_y_id;
    assign node_x_id = NODE_ID[3:0];
    assign node_y_id = NODE_ID[7:4];

    // ========================================================================
    // ACL Table Initialization
    // ========================================================================
    acl_entry_t acl_table [NUM_ACL_ENTRIES];

    initial begin
        // Rule 0: 0x0000_0000 - 0x7FFF_FFFF, all nodes, read/write
        acl_table[0].base_addr = 32'h0000_0000;
        acl_table[0].end_addr = 32'h7FFF_FFFF;
        acl_table[0].allowed_nodes = 16'hFFFF;
        acl_table[0].read_en = 1'b1;
        acl_table[0].write_en = 1'b1;

        // Rule 1: 0x8000_0000 - 0x8FFF_FFFF, CPU only (node 0), read/write
        acl_table[1].base_addr = 32'h8000_0000;
        acl_table[1].end_addr = 32'h8FFF_FFFF;
        acl_table[1].allowed_nodes = 16'h0001;
        acl_table[1].read_en = 1'b1;
        acl_table[1].write_en = 1'b1;

        // Rule 2: 0x9000_0000 - 0xFFFF_FFFF, all nodes, read-only
        acl_table[2].base_addr = 32'h9000_0000;
        acl_table[2].end_addr = 32'hFFFF_FFFF;
        acl_table[2].allowed_nodes = 16'hFFFF;
        acl_table[2].read_en = 1'b1;
        acl_table[2].write_en = 1'b0;

        // Rule 3: unused
        acl_table[3].base_addr = 32'h0;
        acl_table[3].end_addr = 32'h0;
        acl_table[3].allowed_nodes = 16'h0;
        acl_table[3].read_en = 1'b0;
        acl_table[3].write_en = 1'b0;
    end

    // ========================================================================
    // FSM States
    // ========================================================================
    typedef enum logic [1:0] {
        IDLE,
        CHECK,
        FORWARD,
        DENY
    } state_e;

    state_e state_curr, state_next;

    // ========================================================================
    // Internal Signals
    // ========================================================================
    logic        req_we_r;
    logic [31:0] req_addr_r;
    logic [31:0] req_wdata_r;
    logic [3:0]  req_wstrb_r;
    logic [7:0]  req_src_r;
    logic [109:0] req_payload_r;

    logic access_granted;
    logic mem_resp_received;

    // ========================================================================
    // ACL Checker Instance
    // ========================================================================
    acl_checker #(
        .NUM_ACL_ENTRIES(NUM_ACL_ENTRIES)
    ) u_acl_checker (
        .addr(req_addr_r),
        .src_node(req_src_r),
        .we(req_we_r),
        .acl_table(acl_table),
        .access_granted(access_granted)
    );

    // ========================================================================
    // Request Latching
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_we_r <= 1'b0;
            req_addr_r <= 32'h0;
            req_wdata_r <= 32'h0;
            req_wstrb_r <= 4'h0;
            req_src_r <= 8'h0;
            req_payload_r <= 110'h0;
        end else if (noc_rx.valid && state_curr == IDLE) begin
            req_we_r <= noc_rx.flit.payload[109];
            req_addr_r <= noc_rx.flit.payload[108:77];
            req_wdata_r <= noc_rx.flit.payload[76:45];
            req_wstrb_r <= noc_rx.flit.payload[44:41];
            req_src_r <= noc_rx.flit.src_addr;
            req_payload_r <= noc_rx.flit.payload;
        end
    end

    assign mem_resp_received = noc_rx.valid && (state_curr == FORWARD);

    // ========================================================================
    // Segment 1: State Register
    // ========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_curr <= IDLE;
        end else begin
            state_curr <= state_next;
        end
    end

    // ========================================================================
    // Segment 2: Next State Logic
    // ========================================================================
    always_comb begin
        state_next = state_curr;

        case (state_curr)
            IDLE: begin
                if (noc_rx.valid) begin
                    state_next = CHECK;
                end
            end

            CHECK: begin
                if (access_granted) begin
                    state_next = FORWARD;
                end else begin
                    state_next = DENY;
                end
            end

            FORWARD: begin
                if (mem_resp_received) begin
                    state_next = IDLE;
                end
            end

            DENY: begin
                state_next = IDLE;
            end

            default: state_next = IDLE;
        endcase
    end

    // ========================================================================
    // Segment 3: Output Logic
    // ========================================================================
    always_comb begin
        noc_tx.valid = 1'b0;
        noc_tx.flit.flit_type = FLIT_SINGLE;
        noc_tx.flit.src_addr = NODE_ID;
        noc_tx.flit.dst_addr = 8'h0;
        noc_tx.flit.payload = 110'h0;
        noc_tx.vc_id = 2'b01;

        case (state_curr)
            FORWARD: begin
                if (!mem_resp_received) begin
                    noc_tx.valid = 1'b1;
                    noc_tx.flit.dst_addr = MEM_NODE_ID;
                    noc_tx.flit.payload = req_payload_r;
                end else begin
                    noc_tx.valid = 1'b1;
                    noc_tx.flit.dst_addr = req_src_r;
                    noc_tx.flit.payload = noc_rx.flit.payload;
                end
            end

            DENY: begin
                noc_tx.valid = 1'b1;
                noc_tx.flit.dst_addr = req_src_r;
                noc_tx.flit.payload[109] = req_we_r;
                noc_tx.flit.payload[108:77] = req_addr_r;
                noc_tx.flit.payload[40:9] = 32'hDEAD_BEEF;
            end

            default: ;
        endcase
    end

    assign noc_rx_bwd.credit = 2'b11;

endmodule
