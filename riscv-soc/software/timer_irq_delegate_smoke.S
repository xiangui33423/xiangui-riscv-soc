.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,  0x60020000
.equ CLINT_BASE,        0x60040000
.equ CLINT_MTIMECMP,    (CLINT_BASE + 0x4000)
.equ CLINT_MTIME,       (CLINT_BASE + 0xBFF8)

.equ FLAG_ADDR,         0x2100
.equ SCAUSE_ADDR,       0x2108
.equ MCAUSE_ADDR,       0x2110
.equ STATUS_ADDR,       0x2118

.equ MSTATUS_MPP_MASK,  0x1800
.equ MSTATUS_MPP_S,     0x0800
.equ MIDELEG_STIP,      0x20
.equ SIE_STIE,          0x20
.equ SSTATUS_SIE,       0x2

_start:
    li t0, FLAG_ADDR
    sd zero, 0(t0)
    sd zero, 8(t0)
    sd zero, 16(t0)
    sd zero, 24(t0)

    la t0, m_trap_handler
    csrw mtvec, t0
    la t0, s_trap_handler
    csrw stvec, t0

    li t0, MIDELEG_STIP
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

    li t0, CLINT_MTIME
    lw t1, 0(t0)          # mtime low
    addi t1, t1, 80
    li t0, CLINT_MTIMECMP
    li t2, -1
    sw t2, 0(t0)          # prevent transient early trigger
    sw zero, 4(t0)        # mtimecmp high
    sw t1, 0(t0)          # mtimecmp low

    li t2, SIE_STIE
    csrs sie, t2
    li t2, SSTATUS_SIE
    csrs sstatus, t2

wait_irq:
    li t3, STATUS_ADDR
    li t4, 2
    sd t4, 0(t3)

    li t3, FLAG_ADDR
    ld t4, 0(t3)
    beqz t4, wait_irq

    li t3, HOST_STATUS_ADDR
    li t4, 1
    sw t4, 0(t3)
1:  j 1b

s_trap_handler:
    csrr t0, scause
    li t1, 0x8000000000000005
    bne t0, t1, fail

    li t2, SCAUSE_ADDR
    sd t0, 0(t2)

    li t2, FLAG_ADDR
    li t3, 1
    sd t3, 0(t2)

    li t4, SIE_STIE
    csrc sie, t4
    sret

m_trap_handler:
    csrr t0, mcause
    li t1, MCAUSE_ADDR
    sd t0, 0(t1)

fail:
    li t0, HOST_STATUS_ADDR
    li t1, 2
    sw t1, 0(t0)
2:  j 2b
