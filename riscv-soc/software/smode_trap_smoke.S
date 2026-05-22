.option norvc
.section .text.start
.globl _start

.equ RESULT_ADDR,         0x2000
.equ STATUS_ADDR,         0x2008
.equ SCAUSE_S_ADDR,       0x2010
.equ SCAUSE_U_ADDR,       0x2018
.equ TRAPCNT_ADDR,        0x2020

.equ MSTATUS_MPP_MASK,    0x1800
.equ MSTATUS_MPP_S,       0x0800
.equ SSTATUS_SPP,         0x0100
.equ MEDELEG_ECALL_SU,    0x0300

_start:
    li t0, RESULT_ADDR
    sd zero, 0(t0)
    sd zero, 8(t0)
    sd zero, 16(t0)
    sd zero, 24(t0)
    sd zero, 32(t0)

    la t0, m_trap_handler
    csrw mtvec, t0
    la t0, s_trap_handler
    csrw stvec, t0

    li t0, MEDELEG_ECALL_SU
    csrw medeleg, t0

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
    li t0, STATUS_ADDR
    li t1, 1
    sd t1, 0(t0)

    li t1, 0x55aa
    csrw sscratch, t1
    csrr t2, sscratch
    bne t1, t2, fail

    ecall

after_s_ecall:
    li t0, STATUS_ADDR
    li t1, 2
    sd t1, 0(t0)

    csrr t0, sstatus
    li t1, SSTATUS_SPP
    not t1, t1
    and t0, t0, t1
    csrw sstatus, t0

    la t0, user_entry
    csrw sepc, t0
    sret

user_entry:
    li t0, STATUS_ADDR
    li t1, 3
    sd t1, 0(t0)
    ecall

user_after_ecall:
    li t0, STATUS_ADDR
    li t1, 4
    sd t1, 0(t0)
    li t0, RESULT_ADDR
    li t1, 1
    sd t1, 0(t0)
1:  j 1b

s_trap_handler:
    csrr t0, scause
    li t1, TRAPCNT_ADDR
    ld t2, 0(t1)

    beqz t2, handle_s_ecall
    li t3, 1
    beq t2, t3, handle_u_ecall
    j fail

handle_s_ecall:
    li t3, 9
    bne t0, t3, fail
    li t4, SCAUSE_S_ADDR
    sd t0, 0(t4)
    addi t2, t2, 1
    sd t2, 0(t1)
    la t5, after_s_ecall
    csrw sepc, t5
    sret

handle_u_ecall:
    li t3, 8
    bne t0, t3, fail
    li t4, SCAUSE_U_ADDR
    sd t0, 0(t4)
    addi t2, t2, 1
    sd t2, 0(t1)
    la t5, user_after_ecall
    csrw sepc, t5
    sret

m_trap_handler:
fail:
    li t0, RESULT_ADDR
    li t1, 0xdead
    sd t1, 0(t0)
2:  j 2b
