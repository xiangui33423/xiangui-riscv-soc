// ============================================================================
// GPU Example: Vector Addition
// ============================================================================
// Demonstrates using GPU from CPU to perform parallel vector addition
// ============================================================================

#include "gpu_driver.h"

// Vector addition kernel for GPU
// Each of 16 cores computes: result[tid] = a[tid] + b[tid]
void gpu_vector_add_example() {
    // GPU program (simplified)
    uint32_t gpu_prog[] = {
        // r1 = thread_id (assume pre-loaded)
        // r2 = base_addr_a
        // r3 = base_addr_b
        // r4 = base_addr_result

        // Load a[tid]: r5 = mem[r2 + r1*4]
        gpu_inst_i(GPU_OP_LOADSH, 5, 2, 0),

        // Load b[tid]: r6 = mem[r3 + r1*4]
        gpu_inst_i(GPU_OP_LOADSH, 6, 3, 0),

        // Add: r7 = r5 + r6
        gpu_inst_r(GPU_OP_ADD, 7, 5, 6),

        // Store result[tid]: mem[r4 + r1*4] = r7
        gpu_inst_i(GPU_OP_STORESH, 7, 4, 0),

        // Barrier sync
        gpu_inst_r(GPU_OP_BARRIER, 0, 0, 0),

        // Halt
        gpu_inst_r(GPU_OP_HALT, 0, 0, 0)
    };

    // Initialize GPU-0
    gpu_init(GPU0_NODE_ADDR);

    // Load program
    gpu_load_program(GPU0_NODE_ADDR, gpu_prog,
                     sizeof(gpu_prog)/sizeof(gpu_prog[0]));

    // Launch kernel
    gpu_launch_sync(GPU0_NODE_ADDR);
}

// Matrix multiplication offload
void gpu_matmul_example() {
    uint32_t gpu_prog[] = {
        // Simplified matrix multiply kernel
        gpu_inst_r(GPU_OP_MUL, 1, 2, 3),
        gpu_inst_r(GPU_OP_ADD, 4, 4, 1),
        gpu_inst_r(GPU_OP_BARRIER, 0, 0, 0),
        gpu_inst_r(GPU_OP_HALT, 0, 0, 0)
    };

    gpu_init(GPU0_NODE_ADDR);
    gpu_load_program(GPU0_NODE_ADDR, gpu_prog, 4);
    gpu_launch_sync(GPU0_NODE_ADDR);
}

// Main demo
int main() {
    // Example 1: Vector addition
    gpu_vector_add_example();

    // Example 2: Matrix multiply
    gpu_matmul_example();

    return 0;
}
