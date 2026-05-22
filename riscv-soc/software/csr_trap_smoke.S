.option norvc
.section .text
.globl _start

_start:
    la   sp, __stack_top

    la   t0, trap_handler
    csrw mtvec, t0

    li   t1, 0x12345678
    csrw mscratch, t1
    csrr t2, mscratch
    bne  t2, t1, fail

    csrrwi t3, mscratch, 5
    bne    t3, t1, fail
    csrr   t4, mscratch
    li     t5, 5
    bne    t4, t5, fail

    ecall

    li   t6, 0x2008
    ld   t0, 0(t6)
    li   t1, 1
    bne  t0, t1, fail

    li   t6, 0x2000
    li   t0, 1
    sd   t0, 0(t6)

pass_loop:
    j pass_loop

fail:
    li   t6, 0x2000
    li   t0, 0xdead
    sd   t0, 0(t6)

fail_loop:
    j fail_loop

trap_handler:
    li   t6, 0x2008
    ld   t0, 0(t6)
    addi t0, t0, 1
    sd   t0, 0(t6)

    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
