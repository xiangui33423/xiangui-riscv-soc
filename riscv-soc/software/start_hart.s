.section .text.start
.globl _start

_start:
    csrr t0, mhartid
    la sp, __stack_top
    slli t1, t0, 13
    sub sp, sp, t1
    call main
1:
    j 1b
