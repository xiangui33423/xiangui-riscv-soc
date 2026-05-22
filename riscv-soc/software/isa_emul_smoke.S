.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,    0x60020000

.equ DATA64_PHYS,         0x2010
.equ DATA32_PHYS,         0x2018

.equ ROOT_PT,             0x3000
.equ L1_LOW,              0x4000
.equ L0_LOW,              0x5000
.equ L1_ALIAS,            0x6000
.equ L0_ALIAS,            0x7000

.equ CODE_ALIAS_BASE,     0x40000000
.equ DATA_ALIAS_BASE,     0x40001000

.equ PTE_V,               0x001
.equ PTE_R,               0x002
.equ PTE_W,               0x004
.equ PTE_X,               0x008
.equ PTE_A,               0x040
.equ PTE_D,               0x080
.equ PTE_TABLE,           PTE_V
.equ PTE_CODE,            (PTE_V | PTE_R | PTE_X | PTE_A | PTE_D)
.equ PTE_DATA,            (PTE_V | PTE_R | PTE_W | PTE_A | PTE_D)

.equ SATP_SV39,           0x8000000000000000
.equ MSTATUS_MPP_MASK,    0x1800
.equ MSTATUS_MPP_S,       0x0800
.equ MIDELEG_SSIP_STIP_SEIP, ((1 << 1) | (1 << 5) | (1 << 9))
.equ MEDELEG_LINUX_BASE,  ((1 << 0) | (1 << 3) | (1 << 8) | (1 << 12) | (1 << 13) | (1 << 15))

.equ SBI_LEGACY_CONSOLE_PUTCHAR, 1

_start:
    la t0, m_trap_entry
    csrw mtvec, t0
    la t0, s_fail
    csrw stvec, t0

    li t0, MIDELEG_SSIP_STIP_SEIP
    csrw mideleg, t0
    li t0, MEDELEG_LINUX_BASE
    csrw medeleg, t0

    # preload physical data
    li t0, DATA64_PHYS
    li t1, 0x12345678
    sd t1, 0(t0)
    li t1, 0x80000001
    sw t1, 8(t0)

    # build root page table
    li t0, ROOT_PT
    li t1, ((L1_LOW >> 12) << 10) | PTE_TABLE
    sd t1, 0(t0)
    li t1, ((L1_ALIAS >> 12) << 10) | PTE_TABLE
    sd t1, 8(t0)

    li t0, L1_LOW
    li t1, ((L0_LOW >> 12) << 10) | PTE_TABLE
    sd t1, 0(t0)

    li t0, L0_LOW
    li t1, (0 << 10) | PTE_CODE
    sd t1, 0(t0)
    li t1, (2 << 10) | PTE_DATA
    sd t1, 16(t0)

    li t0, L1_ALIAS
    li t1, ((L0_ALIAS >> 12) << 10) | PTE_TABLE
    sd t1, 0(t0)

    li t0, L0_ALIAS
    li t1, (0 << 10) | PTE_CODE
    sd t1, 0(t0)
    li t1, (2 << 10) | PTE_DATA
    sd t1, 8(t0)

    csrr t0, mstatus
    li t1, MSTATUS_MPP_MASK
    not t1, t1
    and t0, t0, t1
    li t1, MSTATUS_MPP_S
    or t0, t0, t1
    csrw mstatus, t0

    la t0, s_mode_start
    csrw mepc, t0
    mret

s_mode_start:
    li t0, SATP_SV39 | (ROOT_PT >> 12)
    csrw satp, t0
    sfence.vma x0, x0

    li a0, 'E'
    li a7, SBI_LEGACY_CONSOLE_PUTCHAR
    ecall

    # M extension emulation
    li t0, 6
    li t1, 7
    mul t2, t0, t1
    li t3, 42
    bne t2, t3, fail_1

    li t0, 100
    li t1, 9
    divu t2, t0, t1
    remu t3, t0, t1
    li t4, 11
    bne t2, t4, fail_2
    li t4, 1
    bne t3, t4, fail_3

    li t0, -5
    li t1, 7
    mulw t2, t0, t1
    li t3, -35
    bne t2, t3, fail_4

    li t0, -100
    li t1, 9
    divw t2, t0, t1
    remw t3, t0, t1
    li t4, -11
    bne t2, t4, fail_5
    li t4, -1
    bne t3, t4, fail_6

    # 64-bit atomic emulation
    li t0, DATA_ALIAS_BASE + 16
    ld t2, 0(t0)
    li t3, 0x12345678
    bne t2, t3, fail_33
    li t1, 0x20
    amoswap.d t2, t1, (t0)
    li t3, 0x12345678
    bne t2, t3, fail_7
    ld t4, 0(t0)
    li t3, 0x20
    bne t4, t3, fail_8

    li t1, 5
    amoadd.d t2, t1, (t0)
    li t3, 0x20
    bne t2, t3, fail_9
    ld t4, 0(t0)
    li t3, 0x25
    bne t4, t3, fail_10

    li t1, 0x40
    amoor.d t2, t1, (t0)
    li t3, 0x25
    bne t2, t3, fail_11
    ld t4, 0(t0)
    li t3, 0x65
    bne t4, t3, fail_12

    li t1, 0x24
    amoand.d t2, t1, (t0)
    li t3, 0x65
    bne t2, t3, fail_13
    ld t4, 0(t0)
    li t3, 0x24
    bne t4, t3, fail_14

    li t1, 0x33
    amoxor.d t2, t1, (t0)
    li t3, 0x24
    bne t2, t3, fail_15
    ld t4, 0(t0)
    li t3, 0x17
    bne t4, t3, fail_16

    li t1, 0x55
    lr.d t2, (t0)
    li t3, 0x17
    bne t2, t3, fail_17
    sc.d t4, t1, (t0)
    bnez t4, fail_18
    ld t2, 0(t0)
    li t3, 0x55
    bne t2, t3, fail_19

    # 32-bit atomic emulation
    li t0, DATA_ALIAS_BASE + 24
    li t1, 5
    amoswap.w t2, t1, (t0)
    li t3, 0xffffffff80000001
    bne t2, t3, fail_20
    lwu t4, 0(t0)
    li t3, 5
    bne t4, t3, fail_21

    li t1, 3
    amoadd.w t2, t1, (t0)
    li t3, 5
    bne t2, t3, fail_22
    lwu t4, 0(t0)
    li t3, 8
    bne t4, t3, fail_23

    li t1, 0x10
    amoor.w t2, t1, (t0)
    li t3, 8
    bne t2, t3, fail_24
    lwu t4, 0(t0)
    li t3, 0x18
    bne t4, t3, fail_25

    li t1, 0x1f
    amoand.w t2, t1, (t0)
    li t3, 0x18
    bne t2, t3, fail_26
    lwu t4, 0(t0)
    li t3, 0x18
    bne t4, t3, fail_27

    li t1, 0x07
    amoxor.w t2, t1, (t0)
    li t3, 0x18
    bne t2, t3, fail_28
    lwu t4, 0(t0)
    li t3, 0x1f
    bne t4, t3, fail_29

    li t1, 0x33
    lr.w t2, (t0)
    li t3, 0x1f
    bne t2, t3, fail_30
    sc.w t4, t1, (t0)
    bnez t4, fail_31
    lwu t2, 0(t0)
    li t3, 0x33
    bne t2, t3, fail_32

pass:
    csrw satp, zero
    sfence.vma x0, x0
    li t0, HOST_STATUS_ADDR
    li t1, 1
    sw t1, 0(t0)
1:  j 1b

fail_1:  li t6, 1;  j fail
fail_2:  li t6, 2;  j fail
fail_3:  li t6, 3;  j fail
fail_4:  li t6, 4;  j fail
fail_5:  li t6, 5;  j fail
fail_6:  li t6, 6;  j fail
fail_7:  li t6, 7;  j fail
fail_8:  li t6, 8;  j fail
fail_9:  li t6, 9;  j fail
fail_10: li t6, 10; j fail
fail_11: li t6, 11; j fail
fail_12: li t6, 12; j fail
fail_13: li t6, 13; j fail
fail_14: li t6, 14; j fail
fail_15: li t6, 15; j fail
fail_16: li t6, 16; j fail
fail_17: li t6, 17; j fail
fail_18: li t6, 18; j fail
fail_19: li t6, 19; j fail
fail_20: li t6, 20; j fail
fail_21: li t6, 21; j fail
fail_22: li t6, 22; j fail
fail_23: li t6, 23; j fail
fail_24: li t6, 24; j fail
fail_25: li t6, 25; j fail
fail_26: li t6, 26; j fail
fail_27: li t6, 27; j fail
fail_28: li t6, 28; j fail
fail_29: li t6, 29; j fail
fail_30: li t6, 30; j fail
fail_31: li t6, 31; j fail
fail_32: li t6, 32; j fail
fail_33: li t6, 33; j fail

s_fail:
    li t6, 0x80

fail:
    csrw satp, zero
    sfence.vma x0, x0
    li t0, HOST_STATUS_ADDR
    sw t6, 0(t0)
2:  j 2b
