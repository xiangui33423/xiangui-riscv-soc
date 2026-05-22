.section .text.start
.global _start
_start:
    lui sp, 0x10
    addi sp, sp, 0
    jal ra, func1
    lui t0, 0x60000
    li t1, 80
    sb t1, 0(t0)
    ebreak
1:  j 1b

func1:
    addi sp, sp, -16
    sd ra, 8(sp)
    jal ra, func2
    ld ra, 8(sp)
    addi sp, sp, 16
    jalr x0, 0(ra)

func2:
    li a0, 1
    jalr x0, 0(ra)
