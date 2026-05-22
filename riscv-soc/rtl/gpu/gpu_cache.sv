// GPU Cache - Simple direct-mapped cache for global memory
module gpu_cache
#(
    parameter int CACHE_SIZE = 2048,    // 2KB
    parameter int LINE_SIZE = 32,       // 32 bytes per line
    parameter int NUM_LINES = CACHE_SIZE / LINE_SIZE
)(
    input  logic clk,
    input  logic rst_n,

    // CPU side
    input  logic [31:0] cpu_addr,
    input  logic [31:0] cpu_wdata,
    input  logic        cpu_we,
    input  logic        cpu_req,
    output logic [31:0] cpu_rdata,
    output logic        cpu_ack,

    // Memory side
    output logic [31:0] mem_addr,
    output logic [31:0] mem_wdata,
    output logic        mem_we,
    output logic        mem_req,
    input  logic [31:0] mem_rdata,
    input  logic        mem_ack
);

    localparam int INDEX_BITS = $clog2(NUM_LINES);
    localparam int OFFSET_BITS = $clog2(LINE_SIZE);
    localparam int TAG_BITS = 32 - INDEX_BITS - OFFSET_BITS;

    // Cache arrays
    logic [TAG_BITS-1:0] tag_array [NUM_LINES];
    logic                valid_array [NUM_LINES];
    logic [31:0]         data_array [NUM_LINES][LINE_SIZE/4];

    // Address decode
    logic [TAG_BITS-1:0]   tag;
    logic [INDEX_BITS-1:0] index;
    logic [OFFSET_BITS-3:0] word_offset;

    assign tag = cpu_addr[31:32-TAG_BITS];
    assign index = cpu_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS];
    assign word_offset = cpu_addr[OFFSET_BITS-1:2];

    // Hit detection
    logic hit;
    assign hit = valid_array[index] && (tag_array[index] == tag);

    // FSM
    typedef enum logic [1:0] {
        IDLE,
        REFILL,
        WRITE_BACK
    } state_t;

    state_t state;
    logic [2:0] refill_cnt;

    // FSM logic
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            refill_cnt <= 3'h0;
            cpu_ack <= 1'b0;
            mem_req <= 1'b0;
            for (int i = 0; i < NUM_LINES; i++) begin
                valid_array[i] <= 1'b0;
            end
        end else begin
            case (state)
                IDLE: begin
                    cpu_ack <= 1'b0;
                    if (cpu_req) begin
                        if (hit) begin
                            cpu_ack <= 1'b1;
                            if (cpu_we) begin
                                data_array[index][word_offset] <= cpu_wdata;
                            end
                        end else begin
                            state <= REFILL;
                            refill_cnt <= 3'h0;
                            mem_req <= 1'b1;
                        end
                    end
                end

                REFILL: begin
                    if (mem_ack) begin
                        data_array[index][refill_cnt] <= mem_rdata;
                        refill_cnt <= refill_cnt + 1;
                        if (refill_cnt == (LINE_SIZE/4 - 1)) begin
                            valid_array[index] <= 1'b1;
                            tag_array[index] <= tag;
                            mem_req <= 1'b0;
                            state <= IDLE;
                        end
                    end
                end
            endcase
        end
    end

    // Output
    assign cpu_rdata = data_array[index][word_offset];
    assign mem_addr = {cpu_addr[31:OFFSET_BITS], refill_cnt, 2'b00};
    assign mem_wdata = cpu_wdata;
    assign mem_we = 1'b0;

endmodule
