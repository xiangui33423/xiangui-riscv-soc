// ============================================================================
// ACL Checker - Access Control List Checker
// ============================================================================
// Combinational logic module that checks if a memory access is allowed
// based on address range, source node, and read/write permissions.
// ============================================================================
module acl_checker
    import noc_pkg::*;
#(
    parameter int NUM_ACL_ENTRIES = 4
)(
    input  logic [31:0] addr,
    input  logic [7:0]  src_node,
    input  logic        we,
    input  acl_entry_t  acl_table [NUM_ACL_ENTRIES],
    output logic        access_granted
);

    always_comb begin
        access_granted = 1'b0;

        for (int i = 0; i < NUM_ACL_ENTRIES; i++) begin
            if (addr >= acl_table[i].base_addr && addr <= acl_table[i].end_addr) begin
                if (acl_table[i].allowed_nodes[src_node[3:0]]) begin
                    if ((we && acl_table[i].write_en) || (!we && acl_table[i].read_en)) begin
                        access_granted = 1'b1;
                    end
                end
            end
        end
    end

endmodule
