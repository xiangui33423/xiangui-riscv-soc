// Simple GPU standalone test
module tb_gpu_simple;
    import gpu_pkg::*;

    logic clk, rst_n;

    // GPU control signals
    gpu_cmd_e    cmd;
    logic [31:0] cmd_data;
    logic        cmd_valid;
    logic [31:0] status;
    logic        busy;

    // Clock
    initial clk = 0;
    always #5 clk = ~clk;

    // Simplified GPU (just control FSM for test)
    typedef enum logic [1:0] {IDLE, LOAD, RUN, DONE} state_t;
    state_t state;
    logic [7:0] prog_cnt;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            prog_cnt <= 0;
            busy <= 0;
        end else begin
            case (state)
                IDLE: begin
                    if (cmd_valid && cmd == CMD_LOAD_PROG) begin
                        state <= LOAD;
                        prog_cnt <= cmd_data[7:0];
                    end else if (cmd_valid && cmd == CMD_LAUNCH) begin
                        state <= RUN;
                        busy <= 1;
                    end
                end
                LOAD: begin
                    if (cmd_valid) prog_cnt <= prog_cnt - 1;
                    if (prog_cnt == 1) state <= IDLE;
                end
                RUN: begin
                    state <= DONE;
                end
                DONE: begin
                    busy <= 0;
                    state <= IDLE;
                end
            endcase
        end
    end

    assign status = {31'h0, state == IDLE};

    // Test
    initial begin
        rst_n = 0;
        cmd_valid = 0;
        repeat(4) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("[%0t] Load program", $time);
        cmd = CMD_LOAD_PROG;
        cmd_data = 3;
        cmd_valid = 1;
        @(posedge clk);
        cmd_data = 32'h01000000;
        @(posedge clk);
        cmd_data = 32'h02000000;
        @(posedge clk);
        cmd_data = 32'h3F000000;
        @(posedge clk);
        cmd_valid = 0;

        repeat(2) @(posedge clk);
        $display("[%0t] Launch", $time);
        cmd = CMD_LAUNCH;
        cmd_valid = 1;
        @(posedge clk);
        cmd_valid = 0;

        wait(!busy);
        $display("[%0t] GPU done, status=%h", $time, status);
        repeat(5) @(posedge clk);
        $finish;
    end

endmodule
