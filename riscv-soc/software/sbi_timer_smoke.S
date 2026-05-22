.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,  0x60020000
.equ CLINT_BASE,        0x60040000
.equ CLINT_MTIMECMP,    (CLINT_BASE + 0x4000)
.equ CLINT_MTIME,       (CLINT_BASE + 0xBFF8)

.equ SBI_EID_TIME,      0x54494D45

.equ FLAG_ADDR,         0x2200
.equ STATUS_ADDR,       0x2208

.equ MSTATUS_MPP_MASK,  0x1800
.equ MSTATUS_MPP_S,     0x0800
.equ MIDELEG_STIP,      0x20
.equ SIE_STIE,          0x20
.equ SSTATUS_SIE,       0x2

.equ FRAME_SIZE,        256
.equ OFF_RA,            0
.equ OFF_GP,            8
.equ OFF_TP,            16
.equ OFF_T0,            24
.equ OFF_T1,            32
.equ OFF_T2,            40
.equ OFF_S0,            48
.equ OFF_S1,            56
.equ OFF_A0,            64
.equ OFF_A1,            72
.equ OFF_A2,            80
.equ OFF_A3,            88
.equ OFF_A4,            96
.equ OFF_A5,            104
.equ OFF_A6,            112
.equ OFF_A7,            120
.equ OFF_S2,            128
.equ OFF_S3,            136
.equ OFF_S4,            144
.equ OFF_S5,            152
.equ OFF_S6,            160
.equ OFF_S7,            168
.equ OFF_S8,            176
.equ OFF_S9,            184
.equ OFF_S10,           192
.equ OFF_S11,           200
.equ OFF_T3,            208
.equ OFF_T4,            216
.equ OFF_T5,            224
.equ OFF_T6,            232

_start:
    la sp, __stack_top

    li t0, FLAG_ADDR
    sd zero, 0(t0)
    sd zero, 8(t0)

    la t0, m_trap_entry
    csrw mtvec, t0
    la t0, s_trap_entry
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
    li t0, STATUS_ADDR
    li t1, 1
    sd t1, 0(t0)

    li t0, CLINT_MTIME
    lw t1, 0(t0)              # mtime low
    addi t1, t1, 96

    mv a0, t1
    li a6, 0
    li a7, SBI_EID_TIME
    ecall

    bnez a0, fail

    li t0, SIE_STIE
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

fail:
    li t0, HOST_STATUS_ADDR
    li t1, 2
    sw t1, 0(t0)
2:  j 2b

m_trap_entry:
    addi sp, sp, -FRAME_SIZE
    sd ra,   OFF_RA(sp)
    sd gp,   OFF_GP(sp)
    sd tp,   OFF_TP(sp)
    sd t0,   OFF_T0(sp)
    sd t1,   OFF_T1(sp)
    sd t2,   OFF_T2(sp)
    sd s0,   OFF_S0(sp)
    sd s1,   OFF_S1(sp)
    sd a0,   OFF_A0(sp)
    sd a1,   OFF_A1(sp)
    sd a2,   OFF_A2(sp)
    sd a3,   OFF_A3(sp)
    sd a4,   OFF_A4(sp)
    sd a5,   OFF_A5(sp)
    sd a6,   OFF_A6(sp)
    sd a7,   OFF_A7(sp)
    sd s2,   OFF_S2(sp)
    sd s3,   OFF_S3(sp)
    sd s4,   OFF_S4(sp)
    sd s5,   OFF_S5(sp)
    sd s6,   OFF_S6(sp)
    sd s7,   OFF_S7(sp)
    sd s8,   OFF_S8(sp)
    sd s9,   OFF_S9(sp)
    sd s10,  OFF_S10(sp)
    sd s11,  OFF_S11(sp)
    sd t3,   OFF_T3(sp)
    sd t4,   OFF_T4(sp)
    sd t5,   OFF_T5(sp)
    sd t6,   OFF_T6(sp)

    csrr t0, mcause
    li t1, 9
    bne t0, t1, m_fail

    ld t0, OFF_A7(sp)
    li t1, SBI_EID_TIME
    bne t0, t1, m_fail

    ld t0, OFF_A6(sp)
    bnez t0, m_fail

    ld t0, OFF_A0(sp)

    li t1, CLINT_MTIMECMP
    li t2, -1
    sw t2, 0(t1)              # prevent transient early trigger
    sw zero, 4(t1)
    sw t0, 0(t1)

    sd zero, OFF_A0(sp)       # SBI success
    sd zero, OFF_A1(sp)

    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0

    ld ra,   OFF_RA(sp)
    ld gp,   OFF_GP(sp)
    ld tp,   OFF_TP(sp)
    ld t0,   OFF_T0(sp)
    ld t1,   OFF_T1(sp)
    ld t2,   OFF_T2(sp)
    ld s0,   OFF_S0(sp)
    ld s1,   OFF_S1(sp)
    ld a0,   OFF_A0(sp)
    ld a1,   OFF_A1(sp)
    ld a2,   OFF_A2(sp)
    ld a3,   OFF_A3(sp)
    ld a4,   OFF_A4(sp)
    ld a5,   OFF_A5(sp)
    ld a6,   OFF_A6(sp)
    ld a7,   OFF_A7(sp)
    ld s2,   OFF_S2(sp)
    ld s3,   OFF_S3(sp)
    ld s4,   OFF_S4(sp)
    ld s5,   OFF_S5(sp)
    ld s6,   OFF_S6(sp)
    ld s7,   OFF_S7(sp)
    ld s8,   OFF_S8(sp)
    ld s9,   OFF_S9(sp)
    ld s10,  OFF_S10(sp)
    ld s11,  OFF_S11(sp)
    ld t3,   OFF_T3(sp)
    ld t4,   OFF_T4(sp)
    ld t5,   OFF_T5(sp)
    ld t6,   OFF_T6(sp)
    addi sp, sp, FRAME_SIZE
    mret

m_fail:
    addi sp, sp, FRAME_SIZE
    j fail

s_trap_entry:
    addi sp, sp, -FRAME_SIZE
    sd ra,   OFF_RA(sp)
    sd gp,   OFF_GP(sp)
    sd tp,   OFF_TP(sp)
    sd t0,   OFF_T0(sp)
    sd t1,   OFF_T1(sp)
    sd t2,   OFF_T2(sp)
    sd s0,   OFF_S0(sp)
    sd s1,   OFF_S1(sp)
    sd a0,   OFF_A0(sp)
    sd a1,   OFF_A1(sp)
    sd a2,   OFF_A2(sp)
    sd a3,   OFF_A3(sp)
    sd a4,   OFF_A4(sp)
    sd a5,   OFF_A5(sp)
    sd a6,   OFF_A6(sp)
    sd a7,   OFF_A7(sp)
    sd s2,   OFF_S2(sp)
    sd s3,   OFF_S3(sp)
    sd s4,   OFF_S4(sp)
    sd s5,   OFF_S5(sp)
    sd s6,   OFF_S6(sp)
    sd s7,   OFF_S7(sp)
    sd s8,   OFF_S8(sp)
    sd s9,   OFF_S9(sp)
    sd s10,  OFF_S10(sp)
    sd s11,  OFF_S11(sp)
    sd t3,   OFF_T3(sp)
    sd t4,   OFF_T4(sp)
    sd t5,   OFF_T5(sp)
    sd t6,   OFF_T6(sp)

    csrr t0, scause
    li t1, 0x8000000000000005
    bne t0, t1, s_fail

    li t0, FLAG_ADDR
    li t1, 1
    sd t1, 0(t0)

    li t0, SIE_STIE
    csrc sie, t0

    ld ra,   OFF_RA(sp)
    ld gp,   OFF_GP(sp)
    ld tp,   OFF_TP(sp)
    ld t0,   OFF_T0(sp)
    ld t1,   OFF_T1(sp)
    ld t2,   OFF_T2(sp)
    ld s0,   OFF_S0(sp)
    ld s1,   OFF_S1(sp)
    ld a0,   OFF_A0(sp)
    ld a1,   OFF_A1(sp)
    ld a2,   OFF_A2(sp)
    ld a3,   OFF_A3(sp)
    ld a4,   OFF_A4(sp)
    ld a5,   OFF_A5(sp)
    ld a6,   OFF_A6(sp)
    ld a7,   OFF_A7(sp)
    ld s2,   OFF_S2(sp)
    ld s3,   OFF_S3(sp)
    ld s4,   OFF_S4(sp)
    ld s5,   OFF_S5(sp)
    ld s6,   OFF_S6(sp)
    ld s7,   OFF_S7(sp)
    ld s8,   OFF_S8(sp)
    ld s9,   OFF_S9(sp)
    ld s10,  OFF_S10(sp)
    ld s11,  OFF_S11(sp)
    ld t3,   OFF_T3(sp)
    ld t4,   OFF_T4(sp)
    ld t5,   OFF_T5(sp)
    ld t6,   OFF_T6(sp)
    addi sp, sp, FRAME_SIZE
    sret

s_fail:
    addi sp, sp, FRAME_SIZE
    j fail
