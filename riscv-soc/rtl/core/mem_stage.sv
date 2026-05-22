// ============================================================================
// Memory (MEM) Stage
// ============================================================================
// Description: Handles data memory access via simple req/ack interface.
//              Performs load/store operations with alignment checking.
// ============================================================================

import riscv32i_pkg::*;

module mem_stage #(
    parameter ENABLE_MISALIGN_TRAP = 1
) (
    input  logic        clk,
    input  logic        rst_n,

    // Inputs from EX/MEM pipeline registers
    input  logic [31:0] ex_mem_alu_result,      // Address for load/store
    input  logic [31:0] ex_mem_rs2_data,        // Data to store
    input  logic        ex_mem_mem_read,
    input  logic        ex_mem_mem_write,
    input  logic [2:0]  ex_mem_mem_size,
    input  logic        ex_mem_mem_unsigned,
    input  logic        ex_mem_valid,

    // Simple req/ack data memory interface
    output logic        d_req,    // request valid; hold until d_ack
    output logic        d_we,     // 1 = write, 0 = read
    output logic [31:0] d_addr,
    output logic [31:0] d_wdata,
    output logic [3:0]  d_wstrb,
    input  logic [31:0] d_rdata,  // valid when d_ack && !d_we
    input  logic        d_ack,    // 1-cycle pulse: transaction complete

    // Output to MEM/WB pipeline register
    output logic [31:0] mem_data,
    output logic        mem_data_valid,

    // Stall signal when MEM stage is busy
    output logic        mem_busy,

    // Exception outputs
    output logic        load_addr_misaligned,
    output logic        store_addr_misaligned
);

    // ========================================================================
    // Address alignment check
    // ========================================================================
    logic load_misalign;
    logic store_misalign;

    always_comb begin
        load_misalign  = 1'b0;
        store_misalign = 1'b0;
        if (ENABLE_MISALIGN_TRAP) begin
            case (ex_mem_mem_size)
                MEM_HALF: begin
                    load_misalign  = ex_mem_mem_read  && (ex_mem_alu_result[0] != 1'b0);
                    store_misalign = ex_mem_mem_write && (ex_mem_alu_result[0] != 1'b0);
                end
                MEM_WORD: begin
                    load_misalign  = ex_mem_mem_read  && (ex_mem_alu_result[1:0] != 2'b00);
                    store_misalign = ex_mem_mem_write && (ex_mem_alu_result[1:0] != 2'b00);
                end
                default: ;
            endcase
        end
    end

    assign load_addr_misaligned  = load_misalign  && ex_mem_valid;
    assign store_addr_misaligned = store_misalign && ex_mem_valid;

    // ========================================================================
    // FSM: IDLE → WAIT_ACK → IDLE
    // ========================================================================
    typedef enum logic { IDLE, WAIT_ACK } state_e;
    state_e state_curr, state_next;

    // Holding registers (keep signals stable during multi-cycle transactions)
    logic [31:0] addr_hold;
    logic [31:0] wdata_hold;
    logic [3:0]  wstrb_hold;
    logic [2:0]  mem_size_hold;
    logic        mem_unsigned_hold;
    logic        we_hold;

    // mem_busy: stall pipeline while transaction is in flight, or while a
    // load is about to start (prevents 1-cycle timing hole on IDLE→WAIT_ACK).
    assign mem_busy = (state_curr != IDLE) ||
                      (ex_mem_valid && ex_mem_mem_read &&
                       !load_misalign && !mem_data_valid);

    // Segment 1: state register + latch
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_curr        <= IDLE;
            addr_hold         <= '0;
            wdata_hold        <= '0;
            wstrb_hold        <= '0;
            mem_size_hold     <= '0;
            mem_unsigned_hold <= '0;
            we_hold           <= '0;
        end else begin
            state_curr <= state_next;

            if (state_curr == IDLE && state_next == WAIT_ACK) begin
                addr_hold         <= ex_mem_alu_result;
                mem_size_hold     <= ex_mem_mem_size;
                mem_unsigned_hold <= ex_mem_mem_unsigned;
                we_hold           <= ex_mem_mem_write;

                case (ex_mem_mem_size)
                    MEM_BYTE: begin
                        case (ex_mem_alu_result[1:0])
                            2'b00: begin wdata_hold <= {24'h0, ex_mem_rs2_data[7:0]};       wstrb_hold <= 4'b0001; end
                            2'b01: begin wdata_hold <= {16'h0, ex_mem_rs2_data[7:0], 8'h0}; wstrb_hold <= 4'b0010; end
                            2'b10: begin wdata_hold <= {8'h0, ex_mem_rs2_data[7:0], 16'h0}; wstrb_hold <= 4'b0100; end
                            2'b11: begin wdata_hold <= {ex_mem_rs2_data[7:0], 24'h0};        wstrb_hold <= 4'b1000; end
                            default: ;
                        endcase
                    end
                    MEM_HALF: begin
                        case (ex_mem_alu_result[1])
                            1'b0: begin wdata_hold <= {16'h0, ex_mem_rs2_data[15:0]};  wstrb_hold <= 4'b0011; end
                            1'b1: begin wdata_hold <= {ex_mem_rs2_data[15:0], 16'h0};  wstrb_hold <= 4'b1100; end
                            default: ;
                        endcase
                    end
                    MEM_WORD: begin
                        wdata_hold <= ex_mem_rs2_data;
                        wstrb_hold <= 4'b1111;
                    end
                    default: begin
                        wdata_hold <= '0;
                        wstrb_hold <= '0;
                    end
                endcase
            end
        end
    end

    // Segment 2: next-state logic
    always_comb begin
        state_next = state_curr;
        case (state_curr)
            IDLE: begin
                if (ex_mem_valid && !load_misalign && !store_misalign && !mem_data_valid &&
                    (ex_mem_mem_read || ex_mem_mem_write))
                    state_next = WAIT_ACK;
            end
            WAIT_ACK: begin
                if (d_ack)
                    state_next = IDLE;
            end
            default: state_next = IDLE;
        endcase
    end

    // Segment 3: output logic
    assign d_req   = (state_curr == WAIT_ACK);
    assign d_we    = we_hold;
    assign d_addr  = addr_hold;
    assign d_wdata = wdata_hold;
    assign d_wstrb = wstrb_hold;

    // ========================================================================
    // Read data capture and alignment
    // ========================================================================
    logic [31:0] mem_data_raw;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_data_raw   <= '0;
            mem_data_valid <= 1'b0;
        end else if (d_ack && !we_hold) begin
            mem_data_raw   <= d_rdata;
            mem_data_valid <= 1'b1;
        end else begin
            mem_data_valid <= 1'b0;
        end
    end

    logic [7:0]  byte_data;
    logic [15:0] half_data;
    logic [31:0] mem_data_aligned;

    always_comb begin
        mem_data_aligned = '0;
        byte_data        = '0;
        half_data        = '0;

        case (mem_size_hold)
            MEM_BYTE: begin
                case (addr_hold[1:0])
                    2'b00: byte_data = mem_data_raw[7:0];
                    2'b01: byte_data = mem_data_raw[15:8];
                    2'b10: byte_data = mem_data_raw[23:16];
                    2'b11: byte_data = mem_data_raw[31:24];
                    default: byte_data = '0;
                endcase
                mem_data_aligned = mem_unsigned_hold ?
                    {24'h0, byte_data} : {{24{byte_data[7]}}, byte_data};
            end
            MEM_HALF: begin
                case (addr_hold[1])
                    1'b0: half_data = mem_data_raw[15:0];
                    1'b1: half_data = mem_data_raw[31:16];
                    default: half_data = '0;
                endcase
                mem_data_aligned = mem_unsigned_hold ?
                    {16'h0, half_data} : {{16{half_data[15]}}, half_data};
            end
            MEM_WORD:    mem_data_aligned = mem_data_raw;
            default:     mem_data_aligned = '0;
        endcase
    end

    assign mem_data = mem_data_aligned;

endmodule
