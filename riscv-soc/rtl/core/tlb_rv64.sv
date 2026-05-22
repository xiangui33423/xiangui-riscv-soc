// ============================================================================
// TLB RV64 - SV39 support
// ----------------------------------------------------------------------------
// 16-entry fully-associative TLB with coarse LRU replacement.
// Supports 4 KiB / 2 MiB / 1 GiB leaf mappings.
// ============================================================================

module tlb_rv64 #(
    parameter ENTRIES = 16
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [63:0] vaddr,
    input  logic        lookup_en,
    output logic        hit,
    output logic [63:0] paddr,
    output logic [7:0]  pte_flags,
    output logic [1:0]  page_level,

    input  logic        update_en,
    input  logic [26:0] vpn_in,
    input  logic [43:0] ppn_in,
    input  logic [7:0]  flags_in,
    input  logic [1:0]  level_in,

    input  logic        flush
);

    logic [26:0] vpn_array   [ENTRIES];
    logic [43:0] ppn_array   [ENTRIES];
    logic [7:0]  flags_array [ENTRIES];
    logic [1:0]  level_array [ENTRIES];
    logic        valid_array [ENTRIES];
    logic [3:0]  lru_counter [ENTRIES];

    logic [26:0] vpn;
    integer match_idx;
    integer replace_idx;
    logic   found_invalid;

    function automatic logic vpn_match(
        input logic [26:0] req_vpn,
        input logic [26:0] ent_vpn,
        input logic [1:0]  ent_level
    );
        begin
            case (ent_level)
                2'd2: vpn_match = (req_vpn[26:18] == ent_vpn[26:18]);
                2'd1: vpn_match = (req_vpn[26:9]  == ent_vpn[26:9]);
                default: vpn_match = (req_vpn == ent_vpn);
            endcase
        end
    endfunction

    function automatic [63:0] compose_paddr(
        input logic [63:0] vaddr_i,
        input logic [43:0] ppn_i,
        input logic [1:0]  level_i
    );
        begin
            case (level_i)
                2'd2: compose_paddr = {8'h00, ppn_i[43:18], vaddr_i[29:0]};
                2'd1: compose_paddr = {8'h00, ppn_i[43:9],  vaddr_i[20:0]};
                default: compose_paddr = {8'h00, ppn_i, vaddr_i[11:0]};
            endcase
        end
    endfunction

    assign vpn = vaddr[38:12];

    always_comb begin
        hit = 1'b0;
        paddr = vaddr;
        pte_flags = 8'h00;
        page_level = 2'd0;
        match_idx = -1;

        for (int i = 0; i < ENTRIES; i++) begin
            if (!hit && valid_array[i] && vpn_match(vpn, vpn_array[i], level_array[i])) begin
                hit = 1'b1;
                paddr = compose_paddr(vaddr, ppn_array[i], level_array[i]);
                pte_flags = flags_array[i];
                page_level = level_array[i];
                match_idx = i;
            end
        end
    end

    always_comb begin
        replace_idx = 0;
        found_invalid = 1'b0;
        for (int i = 0; i < ENTRIES; i++) begin
            if (!found_invalid && !valid_array[i]) begin
                replace_idx = i;
                found_invalid = 1'b1;
            end
        end
        if (!found_invalid) begin
            for (int i = 0; i < ENTRIES; i++) begin
                if (lru_counter[i] >= lru_counter[replace_idx])
                    replace_idx = i;
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n || flush) begin
            for (int i = 0; i < ENTRIES; i++) begin
                vpn_array[i] <= '0;
                ppn_array[i] <= '0;
                flags_array[i] <= '0;
                level_array[i] <= '0;
                valid_array[i] <= 1'b0;
                lru_counter[i] <= '0;
            end
        end else if (update_en) begin
            if (match_idx >= 0) begin
                vpn_array[match_idx] <= vpn_in;
                ppn_array[match_idx] <= ppn_in;
                flags_array[match_idx] <= flags_in;
                level_array[match_idx] <= level_in;
                valid_array[match_idx] <= 1'b1;
                lru_counter[match_idx] <= '0;
                for (int i = 0; i < ENTRIES; i++) begin
                    if ((i != match_idx) && valid_array[i])
                        lru_counter[i] <= lru_counter[i] + 1'b1;
                end
            end else begin
                vpn_array[replace_idx] <= vpn_in;
                ppn_array[replace_idx] <= ppn_in;
                flags_array[replace_idx] <= flags_in;
                level_array[replace_idx] <= level_in;
                valid_array[replace_idx] <= 1'b1;
                lru_counter[replace_idx] <= '0;
                for (int i = 0; i < ENTRIES; i++) begin
                    if ((i != replace_idx) && valid_array[i])
                        lru_counter[i] <= lru_counter[i] + 1'b1;
                end
            end
        end else if (lookup_en && hit && (match_idx >= 0)) begin
            for (int i = 0; i < ENTRIES; i++) begin
                if (i == match_idx)
                    lru_counter[i] <= '0;
                else if (valid_array[i])
                    lru_counter[i] <= lru_counter[i] + 1'b1;
            end
        end
    end

endmodule
