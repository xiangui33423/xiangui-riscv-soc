// ============================================================================
// RV64 LSU wrapper
// ----------------------------------------------------------------------------
// - One in-flight load/store at a time
// - 128-bit memory line interface
// - Byte/half/word/dword load sign/zero extension
// - Store data aligned within the 128-bit line
// ============================================================================

module lsu_rv64 (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         mem_read,
    input  logic         mem_write,
    input  logic         atomic_valid,
    input  logic [4:0]   atomic_op,
    input  logic [63:0]  addr,
    input  logic [63:0]  wdata,
    input  logic [2:0]   funct3,
    input  logic         reservation_inv_valid,
    input  logic [63:0]  reservation_inv_addr,
    output logic [63:0]  rdata,
    output logic         ready,
    output logic         busy,
    output logic         atomic_active,
    output logic         atomic_is_write,
    output logic [1:0]   atomic_kind,

    output logic [63:0]  axi_araddr,
    output logic         axi_arvalid,
    input  logic         axi_arready,
    input  logic [127:0] axi_rdata,
    input  logic         axi_rvalid,
    output logic         axi_rready,

    output logic [63:0]  axi_awaddr,
    output logic         axi_awvalid,
    input  logic         axi_awready,
    output logic [127:0] axi_wdata,
    output logic         axi_wvalid,
    input  logic         axi_wready,
    input  logic         axi_bvalid,
    output logic         axi_bready
);

    localparam logic [4:0] AMO_ADD    = 5'b00000;
    localparam logic [4:0] AMO_SWAP   = 5'b00001;
    localparam logic [4:0] AMO_LR     = 5'b00010;
    localparam logic [4:0] AMO_SC     = 5'b00011;
    localparam logic [4:0] AMO_XOR    = 5'b00100;
    localparam logic [4:0] AMO_OR     = 5'b01000;
    localparam logic [4:0] AMO_AND    = 5'b01100;
    localparam logic [4:0] AMO_MIN    = 5'b10000;
    localparam logic [4:0] AMO_MAX    = 5'b10100;
    localparam logic [4:0] AMO_MINU   = 5'b11000;
    localparam logic [4:0] AMO_MAXU   = 5'b11100;
    localparam logic [1:0] ATOMIC_KIND_NONE = 2'b00;
    localparam logic [1:0] ATOMIC_KIND_LR   = 2'b01;
    localparam logic [1:0] ATOMIC_KIND_SC   = 2'b10;
    localparam logic [1:0] ATOMIC_KIND_AMO  = 2'b11;

    typedef enum logic [3:0] {
        IDLE         = 3'b000,
        READ         = 3'b001,
        WRITE        = 3'b010,
        ATOMIC_READ  = 3'b011,
        ATOMIC_WRITE = 3'b100,
        ATOMIC_RETRY = 3'b101
    } state_t;

    state_t       state;
    logic         req_accepted;
    logic         accepted_mem_read;
    logic         accepted_mem_write;
    logic         accepted_atomic;
    logic [4:0]   atomic_op_reg;
    logic [4:0]   accepted_atomic_op;
    logic [63:0]  req_addr_reg;
    logic [63:0]  addr_reg;
    logic [63:0]  wdata_reg;
    logic [2:0]   funct3_reg;
    logic [127:0] rdata_reg;
    logic [127:0] store_data;
    logic [127:0] atomic_store_data;
    logic [127:0] aligned_data;
    logic [63:0]  shifted_data;
    logic [3:0]   byte_offset;
    logic [63:0]  reservation_addr;
    logic         reservation_valid;
    logic [63:0]  atomic_old_raw;
    logic [63:0]  atomic_store_value;
    logic         atomic_is_word;
    logic [63:0]  current_reservation_addr;
    logic         same_request;
    logic         reservation_inv_hit;
    logic         exclusive_req_inv_hit;
    logic         exclusive_lost_reg;
    logic         sc_reservation_ok;

    function automatic [127:0] pack_store_data(
        input [63:0] value,
        input [2:0]  size_funct3,
        input [3:0]  offset
    );
        begin
            case (size_funct3)
                3'b000: pack_store_data = ({120'h0, value[7:0]}  << (offset * 8));
                3'b001: pack_store_data = ({112'h0, value[15:0]} << (offset * 8));
                3'b010: pack_store_data = ({96'h0,  value[31:0]} << (offset * 8));
                default: pack_store_data = ({64'h0, value}        << (offset * 8));
            endcase
        end
    endfunction

    function automatic [63:0] atomic_result_value(
        input [63:0] old_value,
        input [63:0] rs2_value,
        input [4:0]  op,
        input logic  is_word
    );
        logic [31:0] old_w, rs2_w, res_w;
        logic [63:0] res_d;
        begin
            old_w = old_value[31:0];
            rs2_w = rs2_value[31:0];
            res_w = old_w;
            res_d = old_value;

            if (is_word) begin
                unique case (op)
                    AMO_ADD : res_w = old_w + rs2_w;
                    AMO_SWAP: res_w = rs2_w;
                    AMO_XOR : res_w = old_w ^ rs2_w;
                    AMO_OR  : res_w = old_w | rs2_w;
                    AMO_AND : res_w = old_w & rs2_w;
                    AMO_MIN : res_w = ($signed(old_w) < $signed(rs2_w)) ? old_w : rs2_w;
                    AMO_MAX : res_w = ($signed(old_w) > $signed(rs2_w)) ? old_w : rs2_w;
                    AMO_MINU: res_w = (old_w < rs2_w) ? old_w : rs2_w;
                    AMO_MAXU: res_w = (old_w > rs2_w) ? old_w : rs2_w;
                    default : res_w = rs2_w;
                endcase
                atomic_result_value = {32'h0, res_w};
            end else begin
                unique case (op)
                    AMO_ADD : res_d = old_value + rs2_value;
                    AMO_SWAP: res_d = rs2_value;
                    AMO_XOR : res_d = old_value ^ rs2_value;
                    AMO_OR  : res_d = old_value | rs2_value;
                    AMO_AND : res_d = old_value & rs2_value;
                    AMO_MIN : res_d = ($signed(old_value) < $signed(rs2_value)) ? old_value : rs2_value;
                    AMO_MAX : res_d = ($signed(old_value) > $signed(rs2_value)) ? old_value : rs2_value;
                    AMO_MINU: res_d = (old_value < rs2_value) ? old_value : rs2_value;
                    AMO_MAXU: res_d = (old_value > rs2_value) ? old_value : rs2_value;
                    default : res_d = rs2_value;
                endcase
                atomic_result_value = res_d;
            end
        end
    endfunction

    function automatic [63:0] reservation_key(
        input [63:0] access_addr,
        input [2:0]  size_funct3
    );
        begin
            if (size_funct3 == 3'b010)
                reservation_key = {access_addr[63:2], 2'b00};
            else
                reservation_key = {access_addr[63:3], 3'b000};
        end
    endfunction

    assign byte_offset  = req_addr_reg[3:0];
    assign axi_araddr   = {addr_reg[63:4], 4'b0000};
    assign axi_awaddr   = {addr_reg[63:4], 4'b0000};
    assign axi_arvalid  = (state == READ) || (state == ATOMIC_READ);
    assign axi_awvalid  = (state == WRITE) || (state == ATOMIC_WRITE);
    assign axi_wvalid   = (state == WRITE) || (state == ATOMIC_WRITE);
    assign axi_rready   = 1'b1;
    assign axi_bready   = 1'b1;
    assign axi_wdata    = (state == ATOMIC_WRITE) ? atomic_store_data : store_data;
    assign busy         = (state != IDLE);

    assign aligned_data = rdata_reg >> (byte_offset * 8);
    assign shifted_data = aligned_data[63:0];
    assign atomic_is_word = (funct3_reg == 3'b010);
    assign atomic_old_raw = atomic_is_word ? {32'h0, aligned_data[31:0]} : shifted_data;
    assign atomic_store_value = atomic_result_value(atomic_old_raw, wdata_reg, atomic_op_reg, atomic_is_word);
    assign current_reservation_addr = reservation_key(req_addr_reg, funct3_reg);
    assign reservation_inv_hit = reservation_inv_valid &&
                                 reservation_valid &&
                                 ({reservation_inv_addr[63:4], 4'b0} == {reservation_addr[63:4], 4'b0});
    assign exclusive_req_inv_hit = reservation_inv_valid &&
                                   ((state == ATOMIC_READ) || (state == ATOMIC_WRITE)) &&
                                   ({reservation_inv_addr[63:4], 4'b0} == {current_reservation_addr[63:4], 4'b0});
    assign sc_reservation_ok = reservation_valid &&
                               (reservation_addr == current_reservation_addr) &&
                               !exclusive_lost_reg;
    assign same_request = req_accepted &&
                          (accepted_mem_read  == mem_read)  &&
                          (accepted_mem_write == mem_write) &&
                          (accepted_atomic    == atomic_valid) &&
                          (!atomic_valid || (accepted_atomic_op == atomic_op)) &&
                          (req_addr_reg       == addr)      &&
                          (funct3_reg         == funct3)    &&
                          (!(mem_write || (atomic_valid && (atomic_op != AMO_LR))) || (wdata_reg == wdata));

    assign ready = (state == IDLE) &&
                   ((req_accepted && same_request) || (!mem_read && !mem_write && !atomic_valid));
    assign atomic_active = (state == ATOMIC_READ) || (state == ATOMIC_WRITE);
    assign atomic_is_write = (state == ATOMIC_WRITE);
    assign atomic_kind = !atomic_active ? ATOMIC_KIND_NONE :
                         (atomic_op_reg == AMO_LR) ? ATOMIC_KIND_LR :
                         (atomic_op_reg == AMO_SC) ? ATOMIC_KIND_SC :
                         ATOMIC_KIND_AMO;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state              <= IDLE;
            req_accepted       <= 1'b0;
            accepted_mem_read  <= 1'b0;
            accepted_mem_write <= 1'b0;
            accepted_atomic    <= 1'b0;
            accepted_atomic_op <= 5'h0;
            rdata_reg          <= 128'h0;
            req_addr_reg       <= 64'h0;
            addr_reg           <= 64'h0;
            wdata_reg          <= 64'h0;
            funct3_reg         <= 3'h0;
            atomic_op_reg      <= 5'h0;
            reservation_addr   <= 64'h0;
            reservation_valid  <= 1'b0;
            exclusive_lost_reg <= 1'b0;
        end else begin
            if (reservation_inv_hit)
                reservation_valid <= 1'b0;
            if (exclusive_req_inv_hit)
                exclusive_lost_reg <= 1'b1;

            case (state)
                IDLE: begin
                    if (!mem_read && !mem_write && !atomic_valid) begin
                        req_accepted       <= 1'b0;
                        accepted_mem_read  <= 1'b0;
                        accepted_mem_write <= 1'b0;
                        accepted_atomic    <= 1'b0;
                        accepted_atomic_op <= 5'h0;
                        exclusive_lost_reg <= 1'b0;
                    end else if (!(req_accepted && same_request)) begin
                        if (mem_read) begin
                            state              <= READ;
                            req_accepted       <= 1'b1;
                            accepted_mem_read  <= 1'b1;
                            accepted_mem_write <= 1'b0;
                            accepted_atomic    <= 1'b0;
                            accepted_atomic_op <= 5'h0;
                            req_addr_reg       <= addr;
                            addr_reg           <= addr;
                            funct3_reg         <= funct3;
                        end else if (mem_write) begin
                            state              <= WRITE;
                            req_accepted       <= 1'b1;
                            accepted_mem_read  <= 1'b0;
                            accepted_mem_write <= 1'b1;
                            accepted_atomic    <= 1'b0;
                            accepted_atomic_op <= 5'h0;
                            req_addr_reg       <= addr;
                            addr_reg           <= addr;
                            wdata_reg          <= wdata;
                            funct3_reg         <= funct3;
                            reservation_valid  <= 1'b0;
                            exclusive_lost_reg <= 1'b0;
                        end else if (atomic_valid) begin
                            req_accepted       <= 1'b1;
                            accepted_mem_read  <= 1'b0;
                            accepted_mem_write <= 1'b0;
                            accepted_atomic    <= 1'b1;
                            accepted_atomic_op <= atomic_op;
                            req_addr_reg       <= addr;
                            addr_reg           <= addr;
                            wdata_reg          <= wdata;
                            funct3_reg         <= funct3;
                            atomic_op_reg      <= atomic_op;
                            exclusive_lost_reg <= 1'b0;
                            if (atomic_op == AMO_SC) begin
                                if ((reservation_valid && !reservation_inv_hit) &&
                                    (reservation_addr == reservation_key(addr, funct3))) begin
                                    state     <= ATOMIC_WRITE;
                                end else begin
                                    rdata_reg <= pack_store_data(64'h1, funct3, addr[3:0]);
                                    state     <= IDLE;
                                end
                            end else begin
                                state <= ATOMIC_READ;
                            end
                        end
                    end
                end

                READ: begin
                    if (axi_rvalid) begin
                        rdata_reg <= axi_rdata;
                        state     <= IDLE;
                    end
                end

                WRITE: begin
                    if (axi_bvalid)
                        state <= IDLE;
                end

                ATOMIC_READ: begin
                    if (axi_rvalid) begin
                        rdata_reg <= axi_rdata;
                        if (atomic_op_reg == AMO_LR) begin
                            reservation_addr  <= current_reservation_addr;
                            reservation_valid <= !(exclusive_lost_reg || exclusive_req_inv_hit);
                            state             <= IDLE;
                            exclusive_lost_reg <= 1'b0;
                        end else if (exclusive_lost_reg || exclusive_req_inv_hit) begin
                            reservation_valid <= 1'b0;
                            state             <= ATOMIC_RETRY;
                            exclusive_lost_reg <= 1'b0;
                        end else begin
                            // AMOs also need an exclusive commit phase: if a
                            // peer write invalidates the line before the
                            // subsequent write beat completes, the AMO must
                            // retry instead of losing the concurrent update.
                            reservation_addr  <= current_reservation_addr;
                            reservation_valid <= 1'b1;
                            state             <= ATOMIC_WRITE;
                        end
                    end
                end

                ATOMIC_WRITE: begin
                    if (axi_bvalid) begin
                        if (atomic_op_reg == AMO_SC) begin
                            rdata_reg <= pack_store_data(sc_reservation_ok ? 64'h0 : 64'h1,
                                                         funct3_reg, addr_reg[3:0]);
                            reservation_valid <= 1'b0;
                            exclusive_lost_reg <= 1'b0;
                            state <= IDLE;
                        end else if (!sc_reservation_ok) begin
                            // The L2 write-through path may have been canceled
                            // by a peer invalidate while this AMO write was
                            // in flight. Re-read and retry until the exclusive
                            // update commits.
                            reservation_valid <= 1'b0;
                            exclusive_lost_reg <= 1'b0;
                            state <= ATOMIC_RETRY;
                        end else begin
                            reservation_valid <= 1'b0;
                            exclusive_lost_reg <= 1'b0;
                            state <= IDLE;
                        end
                    end
                end

                ATOMIC_RETRY: begin
                    state <= ATOMIC_READ;
                end

                default: state <= IDLE;
            endcase
        end
    end

    always_comb begin
        case (funct3_reg)
            3'b000: rdata = {{56{shifted_data[7]}},  shifted_data[7:0]};   // LB
            3'b001: rdata = {{48{shifted_data[15]}}, shifted_data[15:0]};  // LH
            3'b010: rdata = {{32{shifted_data[31]}}, shifted_data[31:0]};  // LW
            3'b011: rdata = shifted_data;                                   // LD
            3'b100: rdata = {56'h0, shifted_data[7:0]};                     // LBU
            3'b101: rdata = {48'h0, shifted_data[15:0]};                    // LHU
            3'b110: rdata = {32'h0, shifted_data[31:0]};                    // LWU
            default: rdata = shifted_data;
        endcase
    end

    always_comb begin
        store_data = 128'h0;
        store_data = pack_store_data(wdata_reg, funct3_reg, byte_offset);
        if (atomic_op_reg == AMO_SC)
            atomic_store_data = pack_store_data(wdata_reg, funct3_reg, byte_offset);
        else
            atomic_store_data = pack_store_data(atomic_store_value, funct3_reg, byte_offset);
    end

endmodule
