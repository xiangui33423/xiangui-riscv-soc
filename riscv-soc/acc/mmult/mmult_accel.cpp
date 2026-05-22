#include <ap_int.h>
#include <hls_stream.h>
#include <stdint.h>

/**
 * @brief Matrix multiplication accelerator parameters
 * 
 * These parameters define the maximum dimensions supported by the accelerator
 * and are constrained by available FPGA resources (particularly BRAM).
 */
#define MAX_N 64    // Maximum number of rows in matrix A and output C
#define MAX_K 768   // Maximum shared dimension between matrices A and B
#define MAX_M 768   // Maximum number of columns in matrix B and output C

/** 
 * @brief Memory blocking parameter for column-wise processing
 * 
 * For efficient memory usage, matrix B is processed in blocks of BLOCK_M columns.
 * This reduces on-chip memory requirements while maintaining high throughput.
 */
#define BLOCK_M 256

/**
 * @brief Computation tile size for enhanced parallelism
 * 
 * The tile size determines the dimensions of local buffers used during computation.
 * Larger values increase parallelism but require more FPGA resources.
 */
const int TILE_SIZE = 32;

/**
 * @brief Data type definitions for input and output matrices
 * 
 * Using int8_t for inputs enables efficient storage and computation.
 * int32_t for outputs provides sufficient dynamic range for accumulated results.
 */
#define DTYPE_IN int8_t
#define DTYPE_OUT int32_t

extern "C"
{
    /**
     * @brief Matrix multiplication accelerator with persistent on-chip storage
     * 
     * This function implements an optimized matrix multiplication (C = A×B) where:
     * - Matrix A can be persistent in on-chip memory between calls
     * - Processing is tiled and blocked for optimal FPGA resource utilization
     * - Computation is highly parallelized within each tile
     * 
     * @param A Input matrix A [N×K] (row-major)
     * @param B Input matrix B [K×M] (row-major)
     * @param C Output matrix C [N×M] (row-major)
     * @param N Number of rows in matrix A and output C
     * @param K Shared dimension between matrices A and B
     * @param M Number of columns in matrix B and output C
     * @param update_A Flag to control reloading of matrix A (1=reload, 0=reuse)
     */
    void mmult_accel(const DTYPE_IN *A, const DTYPE_IN *B, DTYPE_OUT *C,
                     int N, int K, int M, int update_A)
    {
        //********************************************************************
        // AXI Memory Interface Configuration:
        // Connects matrices A, B, C to external memory through separate channels
        // with specified depth limits for memory transfers
        //********************************************************************
        #pragma HLS INTERFACE m_axi port = A offset = slave bundle = gmemA depth = MAX_N * MAX_K
        #pragma HLS INTERFACE m_axi port = B offset = slave bundle = gmemB depth = MAX_K * MAX_M
        #pragma HLS INTERFACE m_axi port = C offset = slave bundle = gmemC depth = MAX_N * MAX_M

        //********************************************************************
        // AXI-Lite Control Interface Configuration:
        // Provides host control over function parameters and execution state
        //********************************************************************
        #pragma HLS INTERFACE s_axilite port = A bundle = control
        #pragma HLS INTERFACE s_axilite port = B bundle = control
        #pragma HLS INTERFACE s_axilite port = C bundle = control
        #pragma HLS INTERFACE s_axilite port = N bundle = control
        #pragma HLS INTERFACE s_axilite port = K bundle = control
        #pragma HLS INTERFACE s_axilite port = M bundle = control
        #pragma HLS INTERFACE s_axilite port = update_A bundle = control
        #pragma HLS INTERFACE s_axilite port = return bundle = control

        //********************************************************************
        // Persistent On-Chip Storage for Matrix A:
        // Static allocation ensures data persistence across function calls
        // Dual-port BRAM implementation enables parallel access
        //********************************************************************
        static DTYPE_IN A_bram[MAX_N][MAX_K];
        #pragma HLS BIND_STORAGE variable=A_bram type=ram_2p impl=bram

        // Conditionally reload matrix A from external memory to on-chip BRAM
        // This optimization allows reusing A across multiple calculations
        if(update_A)
        {
            copy_A:
            for (int i = 0; i < N; i++) {
                for (int k = 0; k < K; k++) {
                    #pragma HLS PIPELINE II=1
                    A_bram[i][k] = A[i * K + k];
                }
            }
        }

        //********************************************************************
        // Block-based Processing of Matrix B:
        // Process matrix B in column blocks to optimize memory usage
        // Each block is loaded into on-chip BRAM for efficient access
        //********************************************************************

	/*TODO: Please add your logic design here*/
	
    }
}
