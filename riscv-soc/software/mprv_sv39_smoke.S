.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,    0x60020000
.equ DATA_PHYS,           0x2010
.equ STORE_PHYS,          0x2018

.equ ROOT_PT,             0x3000
.equ L1_LOW,              0x4000
.equ L0_LOW,              0x5000
.equ L1_ALIAS,            0x6000
.equ L0_ALIAS,            0x7000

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
.equ MSTATUS_MPRV,        0x20000

_start:
    la t0, fail
    csrw mtvec, t0

    # preload physical data page
    li t0, DATA_PHYS
    li t1, 0x1122334455667788
    sd t1, 0(t0)
    li t1, 0
    sd t1, 8(t0)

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
    li t1, (2 << 10) | PTE_DATA
    sd t1, 8(t0)

    li t0, SATP_SV39 | (ROOT_PT >> 12)
    csrw satp, t0
    sfence.vma x0, x0

    csrr t0, mstatus
    li t1, MSTATUS_MPP_MASK
    not t1, t1
    and t0, t0, t1
    li t1, MSTATUS_MPP_S
    or t0, t0, t1
    li t1, MSTATUS_MPRV
    or t0, t0, t1
    csrw mstatus, t0

    li t0, DATA_ALIAS_BASE
    ld t1, 16(t0)
    li t2, 0x1122334455667788
    bne t1, t2, fail

    li t2, 0xa5a5a5a55a5a5a5a
    sd t2, 24(t0)

    li t1, MSTATUS_MPRV
    csrc mstatus, t1

    li t0, STORE_PHYS
    ld t1, 0(t0)
    li t2, 0xa5a5a5a55a5a5a5a
    bne t1, t2, fail

pass:
    li t0, HOST_STATUS_ADDR
    li t1, 1
    sw t1, 0(t0)
1:  j 1b

fail:
    li t0, HOST_STATUS_ADDR
    li t1, 2
    sw t1, 0(t0)
2:  j 2b
