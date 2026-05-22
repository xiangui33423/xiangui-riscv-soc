// ============================================================================
// GPU Driver for RISC-V CPU
// ============================================================================
// Minimal C driver to control the MMIO-exposed GPU from CPU software
// ============================================================================

#ifndef GPU_DRIVER_H
#define GPU_DRIVER_H

#include <stdint.h>

// GPU commands (must match gpu_pkg.sv)
typedef enum {
    GPU_CMD_NOP        = 0x0,
    GPU_CMD_LOAD_PROG  = 0x1,
    GPU_CMD_SET_ARGS   = 0x2,
    GPU_CMD_LAUNCH     = 0x3,
    GPU_CMD_READ_REG   = 0x4,
    GPU_CMD_WRITE_REG  = 0x5,
    GPU_CMD_STATUS     = 0x6
} gpu_cmd_t;

// GPU MMIO base addresses
#define GPU0_NODE_ADDR  0x60050000u
#define GPU1_NODE_ADDR  0x60050100u

// GPU register map
#define GPU_REG_CMD       0x00u
#define GPU_REG_DATA      0x04u
#define GPU_REG_STATUS    0x08u
#define GPU_REG_ID        0x0Cu
#define GPU_REG_LAUNCHES  0x10u
#define GPU_REG_RAWSTATUS 0x14u

#define GPU_MMIO_ID       0x47505531u

// GPU status bits
#define GPU_STATUS_IDLE    (1u << 0)
#define GPU_STATUS_RUNNING (1u << 1)

// GPU instruction opcodes (must match gpu_pkg.sv)
#define GPU_OP_ADD      0x01
#define GPU_OP_SUB      0x02
#define GPU_OP_MUL      0x03
#define GPU_OP_LOADSH   0x12
#define GPU_OP_STORESH  0x13
#define GPU_OP_BARRIER  0x20
#define GPU_OP_HALT     0x3F

// ============================================================================
// Low-level GPU command interface
// ============================================================================

static inline void gpu_send_cmd(uint32_t gpu_addr, gpu_cmd_t cmd, uint32_t data) {
    volatile uint32_t *data_reg = (volatile uint32_t *)(uintptr_t)(gpu_addr + GPU_REG_DATA);
    volatile uint32_t *cmd_reg = (volatile uint32_t *)(uintptr_t)(gpu_addr + GPU_REG_CMD);
    *data_reg = data;
    *cmd_reg = (uint32_t)cmd;
}

static inline uint32_t gpu_read_status(uint32_t gpu_addr) {
    volatile uint32_t *status_reg = (volatile uint32_t *)(uintptr_t)(gpu_addr + GPU_REG_STATUS);
    return *status_reg;
}

static inline uint32_t gpu_read_id(uint32_t gpu_addr) {
    volatile uint32_t *id_reg = (volatile uint32_t *)(uintptr_t)(gpu_addr + GPU_REG_ID);
    return *id_reg;
}

static inline int gpu_is_idle(uint32_t gpu_addr) {
    return (gpu_read_status(gpu_addr) & GPU_STATUS_IDLE) != 0;
}

static inline void gpu_wait_idle(uint32_t gpu_addr) {
    while (!gpu_is_idle(gpu_addr));
}

// ============================================================================
// High-level GPU programming interface
// ============================================================================

// Initialize GPU
static inline void gpu_init(uint32_t gpu_addr) {
    gpu_send_cmd(gpu_addr, GPU_CMD_NOP, 0);
    gpu_wait_idle(gpu_addr);
}

// Load GPU program (array of 32-bit instructions)
static inline void gpu_load_program(uint32_t gpu_addr, uint32_t *prog, uint32_t size) {
    gpu_send_cmd(gpu_addr, GPU_CMD_LOAD_PROG, size);
    for (uint32_t i = 0; i < size; i++) {
        gpu_send_cmd(gpu_addr, GPU_CMD_LOAD_PROG, prog[i]);
    }
}

// Launch GPU kernel
static inline void gpu_launch(uint32_t gpu_addr) {
    gpu_send_cmd(gpu_addr, GPU_CMD_LAUNCH, 0);
}

// Launch and wait for completion
static inline void gpu_launch_sync(uint32_t gpu_addr) {
    gpu_launch(gpu_addr);
    gpu_wait_idle(gpu_addr);
}

// ============================================================================
// GPU instruction builders
// ============================================================================

// Build R-type instruction: op rd, rs1, rs2
static inline uint32_t gpu_inst_r(uint8_t op, uint8_t rd, uint8_t rs1, uint8_t rs2) {
    return (op << 26) | (rd << 21) | (rs1 << 16) | (rs2 << 11);
}

// Build I-type instruction: op rd, rs1, imm
static inline uint32_t gpu_inst_i(uint8_t op, uint8_t rd, uint8_t rs1, int16_t imm) {
    return (op << 26) | (rd << 21) | (rs1 << 16) | (imm & 0xFFFF);
}

#endif // GPU_DRIVER_H
