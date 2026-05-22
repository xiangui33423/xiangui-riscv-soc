.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,      0x60020000
.equ MAILBOX_BASE,          0x60010000
.equ MAILBOX_REG_STATUS,    (MAILBOX_BASE + 0x08)
.equ MAILBOX_REG_RXDATA,    (MAILBOX_BASE + 0x0C)
.equ MAILBOX_REG_RXSRC,     (MAILBOX_BASE + 0x10)
.equ MAILBOX_REG_CTRL,      (MAILBOX_BASE + 0x14)
.equ MAILBOX_CTRL_IRQ_EN,   0x1

.equ PLIC_BASE,             0x60080000
.equ PLIC_PRIORITY1,        (PLIC_BASE + 0x000004)
.equ PLIC_ENABLE_S,         (PLIC_BASE + 0x002080)
.equ PLIC_THRESHOLD_S,      (PLIC_BASE + 0x201000)
.equ PLIC_CLAIM_S,          (PLIC_BASE + 0x201004)

.equ FLAG_ADDR,             0x2400
.equ STATUS_ADDR,           0x2408
.equ SCAUSE_ADDR,           0x2410
.equ MCAUSE_ADDR,           0x2418
.equ CLAIM_ADDR,            0x2420
.equ SRC_ADDR,              0x2428
.equ DATA_ADDR,             0x2430

.equ EXPECT_SRC,            0x11
.equ EXPECT_DATA,           0x1234BEEF

.equ MSTATUS_MPP_MASK,      0x1800
.equ MSTATUS_MPP_S,         0x0800
.equ MIDELEG_SEIP,          0x200
.equ SIE_SEIE,              0x200
.equ SSTATUS_SIE,           0x2

_start:
    li t0, FLAG_ADDR
    sd zero, 0(t0)
    sd zero, 8(t0)
    sd zero, 16(t0)
    sd zero, 24(t0)
    sd zero, 32(t0)
    sd zero, 40(t0)
    sd zero, 48(t0)

    la t0, m_trap_handler
    csrw mtvec, t0
    la t0, s_trap_handler
    csrw stvec, t0

    li t0, MIDELEG_SEIP
    csrw mideleg, t0

    csrr t0, mstatus
    li t1, MSTATUS_MPP_MASK
    not t1, t1
    and t0, t0, t1
    li t1, MSTATUS_MPP_S
    or t0, t0, t1
    csrw mstatus, t0

    la t0, s_mode_entry
    csrw mepc, t0
    mret

s_mode_entry:
    li t6, STATUS_ADDR
    li t5, 1
    sd t5, 0(t6)

    li t0, MAILBOX_REG_CTRL
    li t1, MAILBOX_CTRL_IRQ_EN
    sw t1, 0(t0)

    li t0, PLIC_PRIORITY1
    li t1, 1
    sw t1, 0(t0)
    li t0, PLIC_ENABLE_S
    li t1, 2
    sw t1, 0(t0)
    li t0, PLIC_THRESHOLD_S
    sw zero, 0(t0)

    li t0, SIE_SEIE
    csrs sie, t0
    li t0, SSTATUS_SIE
    csrs sstatus, t0

wait_irq:
    li t0, STATUS_ADDR
    li t1, 2
    sd t1, 0(t0)

    li t0, FLAG_ADDR
    ld t1, 0(t0)
    beqz t1, wait_irq

    li t0, HOST_STATUS_ADDR
    li t1, 1
    sw t1, 0(t0)
1:  j 1b

s_trap_handler:
    csrr t0, scause
    li t1, 0x8000000000000009
    bne t0, t1, fail_scause

    li t2, SCAUSE_ADDR
    sd t0, 0(t2)

    li t2, PLIC_CLAIM_S
    lw t3, 0(t2)
    li t4, 1
    bne t3, t4, fail_claim

    li t5, CLAIM_ADDR
    sd t3, 0(t5)

    li t2, MAILBOX_REG_RXSRC
    lw t4, 0(t2)
    li t5, EXPECT_SRC
    bne t4, t5, fail_src

    li t2, SRC_ADDR
    sd t4, 0(t2)

    li t2, MAILBOX_REG_RXDATA
    lw t4, 0(t2)
    li t5, EXPECT_DATA
    bne t4, t5, fail_data

    li t2, DATA_ADDR
    sd t4, 0(t2)

    li t2, PLIC_CLAIM_S
    li t4, 1
    sw t4, 0(t2)

    li t2, FLAG_ADDR
    li t3, 1
    sd t3, 0(t2)

    li t4, SIE_SEIE
    csrc sie, t4
    sret

m_trap_handler:
    csrr t0, mcause
    li t1, MCAUSE_ADDR
    sd t0, 0(t1)
    li t1, 0xEE
    j fail_code

fail_scause:
    li t1, 0xE1
    j fail_code

fail_claim:
    li t1, 0xE2
    j fail_code

fail_src:
    li t1, 0xE3
    j fail_code

fail_data:
    li t1, 0xE4
    j fail_code

fail:
    li t1, 2
fail_code:
    li t0, HOST_STATUS_ADDR
    sw t1, 0(t0)
2:  j 2b
