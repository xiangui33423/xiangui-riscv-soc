.option norvc
.section .text
.globl fw_m_trap_entry
.globl m_trap_entry

.equ FRAME_SIZE, 256
.equ OFF_RA,      0
.equ OFF_SP,      8
.equ OFF_GP,     16
.equ OFF_TP,     24
.equ OFF_T0,     32
.equ OFF_T1,     40
.equ OFF_T2,     48
.equ OFF_S0,     56
.equ OFF_S1,     64
.equ OFF_A0,     72
.equ OFF_A1,     80
.equ OFF_A2,     88
.equ OFF_A3,     96
.equ OFF_A4,    104
.equ OFF_A5,    112
.equ OFF_A6,    120
.equ OFF_A7,    128
.equ OFF_S2,    136
.equ OFF_S3,    144
.equ OFF_S4,    152
.equ OFF_S5,    160
.equ OFF_S6,    168
.equ OFF_S7,    176
.equ OFF_S8,    184
.equ OFF_S9,    192
.equ OFF_S10,   200
.equ OFF_S11,   208
.equ OFF_T3,    216
.equ OFF_T4,    224
.equ OFF_T5,    232
.equ OFF_T6,    240

fw_m_trap_entry:
m_trap_entry:
    addi sp, sp, -FRAME_SIZE
    sd ra,   OFF_RA(sp)
    sd gp,   OFF_GP(sp)
    sd tp,   OFF_TP(sp)
    sd t0,   OFF_T0(sp)
    addi t0, sp, FRAME_SIZE
    sd t0,   OFF_SP(sp)
    ld t0,   OFF_T0(sp)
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

    mv a0, sp
    call fw_m_trap_dispatch

    ld t0,   OFF_SP(sp)
    csrw mscratch, t0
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
    csrrw sp, mscratch, sp
    mret
