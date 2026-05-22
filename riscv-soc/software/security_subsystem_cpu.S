    .section .text
    .globl _start

    .equ SEC_MMIO_BASE,          0x40000000
    .equ SEC_MMIO_R0_BASE,       0x00
    .equ SEC_MMIO_R0_CFG,        0x04
    .equ SEC_MMIO_R3_BASE,       0x08
    .equ SEC_MMIO_R3_CFG,        0x0C
    .equ SEC_MMIO_HEARTBEAT,     0x10
    .equ SEC_MMIO_STATUS,        0x14
    .equ SEC_MMIO_LAST_R0_BASE,  0x18
    .equ SEC_MMIO_LAST_R0_CFG,   0x1C
    .equ SEC_MMIO_LAST_R3_BASE,  0x20
    .equ SEC_MMIO_LAST_R3_CFG,   0x24
    .equ SEC_MMIO_SCAN_COUNT,    0x28

_start:
    li      t0, SEC_MMIO_BASE

1:
    lw      t1, SEC_MMIO_R0_BASE(t0)
    lw      t2, SEC_MMIO_R0_CFG(t0)
    lw      t3, SEC_MMIO_R3_BASE(t0)
    lw      t4, SEC_MMIO_R3_CFG(t0)

    sw      t1, SEC_MMIO_LAST_R0_BASE(t0)
    sw      t2, SEC_MMIO_LAST_R0_CFG(t0)
    sw      t3, SEC_MMIO_LAST_R3_BASE(t0)
    sw      t4, SEC_MMIO_LAST_R3_CFG(t0)

    lw      t5, SEC_MMIO_HEARTBEAT(t0)
    addi    t5, t5, 1
    sw      t5, SEC_MMIO_HEARTBEAT(t0)

    lw      t6, SEC_MMIO_SCAN_COUNT(t0)
    addi    t6, t6, 1
    sw      t6, SEC_MMIO_SCAN_COUNT(t0)

    li      a0, 1
    sw      a0, SEC_MMIO_STATUS(t0)

    jal     x0, 1b
