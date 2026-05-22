// Input Buffer with Virtual Channel support
module input_buffer
    import noc_pkg::*;
(
    input  logic clk,
    input  logic rst_n,

    // Input channel
    input  channel_fwd_t in_fwd,
    output channel_bwd_t in_bwd,

    // Output to routing/arbitration
    output flit_t [NUM_VC-1:0] vc_flit,
    output logic  [NUM_VC-1:0] vc_valid,
    input  logic  [NUM_VC-1:0] vc_grant
);

    // VC buffers
    flit_t buffer [NUM_VC-1:0][VC_DEPTH-1:0];
    logic [$clog2(VC_DEPTH):0] wr_ptr [NUM_VC-1:0];
    logic [$clog2(VC_DEPTH):0] rd_ptr [NUM_VC-1:0];
    logic [$clog2(VC_DEPTH):0] credit_cnt [NUM_VC-1:0];

    genvar g;
    generate
        for (g = 0; g < NUM_VC; g++) begin : gen_vc
            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    wr_ptr[g] <= 0;
                    rd_ptr[g] <= 0;
                    credit_cnt[g] <= VC_DEPTH;
                end else begin
                    if (in_fwd.valid && in_fwd.vc_id[g] && credit_cnt[g] > 0) begin
                        buffer[g][wr_ptr[g][$clog2(VC_DEPTH)-1:0]] <= in_fwd.flit;
                        wr_ptr[g] <= wr_ptr[g] + 1;
                        credit_cnt[g] <= credit_cnt[g] - 1;
                    end

                    if (vc_grant[g] && vc_valid[g]) begin
                        rd_ptr[g] <= rd_ptr[g] + 1;
                        credit_cnt[g] <= credit_cnt[g] + 1;
                    end
                end
            end

            assign vc_valid[g] = (wr_ptr[g] != rd_ptr[g]);
            assign vc_flit[g] = buffer[g][rd_ptr[g][$clog2(VC_DEPTH)-1:0]];
            assign in_bwd.credit[g] = (credit_cnt[g] > 0);
        end
    endgenerate

endmodule
