.option norvc
.section .text.start
.globl _start

.equ RESULT_ADDR, 0x2000
.equ FAIL_ADDR,   0x2008

_start:
    la   t0, trap_fail
    csrw mtvec, t0

    # mul
    li   t0, 6
    li   t1, 7
    mul  t2, t0, t1
    li   t3, 42
    bne  t2, t3, fail_1

    # mulh: (-2^63) * 2 => high 64 bits = -1
    li   t0, 1
    slli t0, t0, 63
    li   t1, 2
    mulh t2, t0, t1
    li   t3, -1
    bne  t2, t3, fail_2

    # mulhsu: (-1) * 2 => high 64 bits = -1
    li   t0, -1
    li   t1, 2
    mulhsu t2, t0, t1
    li   t3, -1
    bne  t2, t3, fail_3

    # mulhu: (2^64-1) * 2 => high 64 bits = 1
    li   t0, -1
    li   t1, 2
    mulhu t2, t0, t1
    li   t3, 1
    bne  t2, t3, fail_4

    # div/rem signed
    li   t0, -100
    li   t1, 9
    div  t2, t0, t1
    li   t3, -11
    bne  t2, t3, fail_5
    rem  t2, t0, t1
    li   t3, -1
    bne  t2, t3, fail_6

    # div/rem unsigned
    li   t0, 100
    li   t1, 9
    divu t2, t0, t1
    li   t3, 11
    bne  t2, t3, fail_7
    remu t2, t0, t1
    li   t3, 1
    bne  t2, t3, fail_8

    # divide by zero / overflow corner cases
    li   t0, 123
    li   t1, 0
    div  t2, t0, t1
    li   t3, -1
    bne  t2, t3, fail_9
    rem  t2, t0, t1
    li   t3, 123
    bne  t2, t3, fail_10

    li   t0, 1
    slli t0, t0, 63
    li   t1, -1
    div  t2, t0, t1
    bne  t2, t0, fail_11
    rem  t2, t0, t1
    bnez t2, fail_12

    # W-form multiply/divide/remainder
    li   t0, -5
    li   t1, 7
    mulw t2, t0, t1
    li   t3, -35
    bne  t2, t3, fail_13

    li   t0, -100
    li   t1, 9
    divw t2, t0, t1
    li   t3, -11
    bne  t2, t3, fail_14
    remw t2, t0, t1
    li   t3, -1
    bne  t2, t3, fail_15

    li   t0, -16                # low32 = 0xfffffff0
    li   t1, 16
    divuw t2, t0, t1
    li   t3, 0x0fffffff
    bne  t2, t3, fail_16

    li   t0, -15                # low32 = 0xfffffff1
    li   t1, 16
    remuw t2, t0, t1
    li   t3, 1
    bne  t2, t3, fail_17

    li   t0, 123
    li   t1, 0
    divw t2, t0, t1
    li   t3, -1
    bne  t2, t3, fail_18

    li   t0, 0xffffffff80000001
    li   t1, 0
    remuw t2, t0, t1
    li   t3, 0xffffffff80000001
    bne  t2, t3, fail_19

    li   t0, 1
    slli t0, t0, 31             # low32 = 0x80000000
    li   t1, -1
    divw t2, t0, t1
    li   t3, 0xffffffff80000000
    bne  t2, t3, fail_20
    remw t2, t0, t1
    bnez t2, fail_21

pass:
    li   t0, RESULT_ADDR
    li   t1, 1
    sd   t1, 0(t0)
1:  j    1b

trap_fail:
    li   t0, FAIL_ADDR
    csrr t1, mcause
    sd   t1, 0(t0)
    li   t0, RESULT_ADDR
    li   t1, -1
    sd   t1, 0(t0)
2:  j    2b

fail_1:  li a0, 1;  j fail
fail_2:  li a0, 2;  j fail
fail_3:  li a0, 3;  j fail
fail_4:  li a0, 4;  j fail
fail_5:  li a0, 5;  j fail
fail_6:  li a0, 6;  j fail
fail_7:  li a0, 7;  j fail
fail_8:  li a0, 8;  j fail
fail_9:  li a0, 9;  j fail
fail_10: li a0, 10; j fail
fail_11: li a0, 11; j fail
fail_12: li a0, 12; j fail
fail_13: li a0, 13; j fail
fail_14: li a0, 14; j fail
fail_15: li a0, 15; j fail
fail_16: li a0, 16; j fail
fail_17: li a0, 17; j fail
fail_18: li a0, 18; j fail
fail_19: li a0, 19; j fail
fail_20: li a0, 20; j fail
fail_21: li a0, 21; j fail

fail:
    li   t0, FAIL_ADDR
    sd   a0, 0(t0)
    li   t0, RESULT_ADDR
    li   t1, -1
    sd   t1, 0(t0)
3:  j    3b
