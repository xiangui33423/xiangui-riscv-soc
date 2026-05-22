// ============================================================================
// TLB - Translation Lookaside Buffer
// ============================================================================
// 16-entry fully-associative TLB with LRU replacement
// ============================================================================

module tlb #(
    parameter ENTRIES = 16
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] vaddr,
    input  logic        lookup_en,
    output logic        hit,
    output logic [31:0] paddr,
    output logic [7:0]  pte_flags,

    input  logic        update_en,
    input  logic [19:0] vpn_in,
    input  logic [21:0] ppn_in,
    input  logic [7:0]  flags_in,

    input  logic        flush
);

    logic [19:0] vpn_array [ENTRIES];
    logic [21:0] ppn_array [ENTRIES];
    logic [7:0] flags_array [ENTRIES];
    logic valid_array [ENTRIES];
    logic [3:0] lru_counter [ENTRIES];

    logic [19:0] vpn;
    assign vpn = vaddr[31:12];

    always_comb begin
        hit = 1'b0;
        paddr = vaddr;
        pte_flags = 8'h0;
        for (int i = 0; i < ENTRIES; i++) begin
            if (valid_array[i] && vpn_array[i] == vpn) begin
                hit = 1'b1;
                paddr = {10'h0, ppn_array[i][9:0], vaddr[11:0]};
                pte_flags = flags_array[i];
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n || flush) begin
            for (int i = 0; i < ENTRIES; i++) begin
                valid_array[i] <= 1'b0;
                lru_counter[i] <= 4'h0;
            end
        end else if (update_en) begin
            for (int i = 0; i < ENTRIES; i++) begin
                if (!valid_array[i] || lru_counter[i] == 4'hF) begin
                    vpn_array[i] <= vpn_in;
                    ppn_array[i] <= ppn_in;
                    flags_array[i] <= flags_in;
                    valid_array[i] <= 1'b1;
                    lru_counter[i] <= 4'h0;
                    break;
                end
            end
        end else if (lookup_en && hit) begin
            for (int i = 0; i < ENTRIES; i++) begin
                if (valid_array[i] && vpn_array[i] == vpn)
                    lru_counter[i] <= 4'h0;
                else if (valid_array[i])
                    lru_counter[i] <= lru_counter[i] + 1'b1;
            end
        end
    end

endmodule
