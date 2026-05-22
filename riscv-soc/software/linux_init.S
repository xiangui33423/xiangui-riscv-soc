.option norvc
.section .text
.globl _start

.equ SYS_DUP,      23
.equ SYS_OPENAT,   56
.equ SYS_WRITE,    64
.equ AT_FDCWD,    -100
.equ O_RDWR,       2

_start:
    li a0, AT_FDCWD
    la a1, console_path
    li a2, O_RDWR
    li a3, 0
    li a7, SYS_OPENAT
    ecall

    bltz a0, 1f
    mv s0, a0

    mv a0, s0
    li a7, SYS_DUP
    ecall

    mv a0, s0
    li a7, SYS_DUP
    ecall

1:
    li s1, 1
    la s2, init_msg
    la s3, init_msg_end
    sub s4, s3, s2

2:
    beqz s4, 3f
    mv a0, s1
    mv a1, s2
    mv a2, s4
    li a7, SYS_WRITE
    ecall
    blez a0, 3f
    add s2, s2, a0
    sub s4, s4, a0
    j 2b

3:  j 3b

.section .rodata
.align 2
console_path:
    .asciz "/dev/console"
.align 2
init_msg:
    .ascii "   .-''''-.\n"
    .ascii "  /  .--.  \\\n"
    .ascii " /  / __ \\  \\\n"
    .ascii " |  |(oo)|  |\n"
    .ascii " |  | __ |  |\n"
    .ascii " |  \\____/  |\n"
    .ascii "  \\  ----  /\n"
    .ascii "   '------'\n"
    .ascii "[ Shin-chan Linux boot OK ]\n"
    .ascii "<LINUX-INIT-OK>\n"
init_msg_end:
