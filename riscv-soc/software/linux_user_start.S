.option norvc
.section .text
.globl _start

.equ SYS_EXIT_GROUP, 94

_start:
    call linux_init_main
    li a7, SYS_EXIT_GROUP
    ecall

1:  j 1b
