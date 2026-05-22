.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,  0x60020000
.equ KERNEL_ENTRY,      0x80200000

.equ MSTATUS_MPP_MASK,  0x1800
.equ MSTATUS_MPP_S,     0x0800

.equ MIDELEG_MASK,      0x222
.equ MEDELEG_MASK,      0xB1FB

_start:
    la sp, __stack_top

    la t0, fw_m_trap_entry
    csrw mtvec, t0

    la t0, fw_s_trap_entry
    csrw stvec, t0

    li t0, MIDELEG_MASK
    csrw mideleg, t0

    li t0, MEDELEG_MASK
    csrw medeleg, t0

    csrr t0, mstatus
    li t1, MSTATUS_MPP_MASK
    not t1, t1
    and t0, t0, t1
    li t1, MSTATUS_MPP_S
    or t0, t0, t1
    csrw mstatus, t0

    li a0, 0
    la a1, fw_dtb
    li t0, KERNEL_ENTRY
    csrw mepc, t0
    mret

fw_s_trap_entry:
    csrr t0, scause
    li t1, HOST_STATUS_ADDR
    li t2, 0xe1000000
    or t2, t2, t0
    sw t2, 0(t1)
1:  j 1b

.section .rodata
.align 3
fw_dtb:
    .incbin "software/minimal_linux.dtb"
