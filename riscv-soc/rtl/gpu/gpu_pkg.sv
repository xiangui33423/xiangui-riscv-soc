// GPU Package - Common definitions
package gpu_pkg;
    // GPU configuration
    parameter int NUM_CORES = 16;           // Number of parallel processing cores
    parameter int WARP_SIZE = 4;            // Threads per warp
    parameter int NUM_WARPS = NUM_CORES / WARP_SIZE;

    // Register file
    parameter int NUM_REGS = 32;            // Registers per thread
    parameter int REG_WIDTH = 32;

    // Memory
    parameter int SHARED_MEM_SIZE = 4096;   // Shared memory bytes
    parameter int GLOBAL_MEM_ADDR_WIDTH = 32;

    // Instruction format
    typedef enum logic [5:0] {
        GPU_NOP    = 6'h00,
        GPU_ADD    = 6'h01,
        GPU_SUB    = 6'h02,
        GPU_MUL    = 6'h03,
        GPU_AND    = 6'h04,
        GPU_OR     = 6'h05,
        GPU_XOR    = 6'h06,
        GPU_SLL    = 6'h07,
        GPU_SRL    = 6'h08,
        GPU_SRA    = 6'h09,
        GPU_SLT    = 6'h0A,
        GPU_SLTU   = 6'h0B,
        GPU_LOAD   = 6'h10,
        GPU_STORE  = 6'h11,
        GPU_LOADSH = 6'h12,  // Load from shared memory
        GPU_STORESH = 6'h13, // Store to shared memory
        GPU_LOADGL = 6'h14,  // Load from global memory
        GPU_STOREGL = 6'h15, // Store to global memory
        GPU_BARRIER = 6'h20,
        GPU_SYNC   = 6'h21,
        GPU_HALT   = 6'h3F
    } gpu_opcode_e;

    // GPU command types
    typedef enum logic [3:0] {
        CMD_NOP        = 4'h0,
        CMD_LOAD_PROG  = 4'h1,
        CMD_SET_ARGS   = 4'h2,
        CMD_LAUNCH     = 4'h3,
        CMD_READ_REG   = 4'h4,
        CMD_WRITE_REG  = 4'h5,
        CMD_STATUS     = 4'h6
    } gpu_cmd_e;

    // GPU status
    typedef struct packed {
        logic idle;
        logic running;
        logic [15:0] pc;
        logic [7:0] active_warps;
    } gpu_status_t;

endpackage
