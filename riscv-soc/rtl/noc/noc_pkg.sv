// NoC Package - Common definitions
package noc_pkg;
    // Mesh configuration
    parameter int MESH_SIZE_X = 4;
    parameter int MESH_SIZE_Y = 4;
    parameter int NUM_NODES = MESH_SIZE_X * MESH_SIZE_Y;

    // Flit configuration
    parameter int FLIT_WIDTH = 128;
    parameter int ADDR_WIDTH = 8;  // [7:4]=Y, [3:0]=X

    // Virtual channels
    parameter int NUM_VC = 2;
    parameter int VC_DEPTH = 4;

    // Flit types
    typedef enum logic [1:0] {
        FLIT_HEAD = 2'b00,
        FLIT_BODY = 2'b01,
        FLIT_TAIL = 2'b10,
        FLIT_SINGLE = 2'b11
    } flit_type_t;

    // Routing directions
    typedef enum logic [2:0] {
        DIR_LOCAL = 3'b000,
        DIR_NORTH = 3'b001,
        DIR_SOUTH = 3'b010,
        DIR_EAST  = 3'b011,
        DIR_WEST  = 3'b100
    } direction_t;

    // Flit structure
    typedef struct packed {
        flit_type_t flit_type;
        logic [ADDR_WIDTH-1:0] src_addr;
        logic [ADDR_WIDTH-1:0] dst_addr;
        logic [FLIT_WIDTH-18:0] payload;
    } flit_t;

    // Channel interface
    typedef struct packed {
        logic valid;
        flit_t flit;
        logic [NUM_VC-1:0] vc_id;
    } channel_fwd_t;

    typedef struct packed {
        logic [NUM_VC-1:0] credit;
    } channel_bwd_t;

    // ACL entry for security island
    typedef struct packed {
        logic [31:0] base_addr;
        logic [31:0] end_addr;
        logic [15:0] allowed_nodes;
        logic        read_en;
        logic        write_en;
    } acl_entry_t;

endpackage
