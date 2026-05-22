.option norvc
.section .text.start
.globl _start

.equ RESULT_ADDR,        0x2000
.equ STATUS_ADDR,        0x2008
.equ DATA_PHYS,          0x2010
.equ STORE_PHYS,         0x2018
.equ TRAPCNT_ADDR,       0x2020

.equ ROOT_PT,            0x3000
.equ L1_LOW,             0x4000
.equ L0_LOW,             0x5000
.equ L1_ALIAS,           0x6000
.equ L0_ALIAS,           0x7000

.equ CODE_ALIAS_BASE,    0x40000000
.equ DATA_ALIAS_BASE,    0x40001000
.equ BAD_ALIAS_BASE,     0x40002000

.equ PTE_V,              0x001
.equ PTE_R,              0x002
.equ PTE_W,              0x004
.equ PTE_X,              0x008
.equ PTE_A,              0x040
.equ PTE_D,              0x080
.equ PTE_TABLE,          PTE_V
.equ PTE_CODE,           (PTE_V | PTE_R | PTE_X | PTE_A | PTE_D)
.equ PTE_DATA,           (PTE_V | PTE_R | PTE_W | PTE_A | PTE_D)

.equ SATP_SV39,          0x8000000000000000
.equ MSTATUS_MPP_MASK,   0x1800
.equ MSTATUS_MPP_S,      0x0800
.equ MEDELEG_PAGE_FAULTS,0x0000b000

_start:
    li t0, RESULT_ADDR
    sd zero, 0(t0)
    sd zero, 8(t0)
    sd zero, 16(t0)
    sd zero, 24(t0)
    sd zero, 32(t0)

    # preload physical data
    li t0, DATA_PHYS
    li t1, 0x1122334455667788
    sd t1, 0(t0)

    # build root page table
    li t0, ROOT_PT
    li t1, ((L1_LOW >> 12) << 10) | PTE_TABLE
    sd t1, 0(t0)                  # vpn2 = 0
    li t1, ((L1_ALIAS >> 12) << 10) | PTE_TABLE
    sd t1, 8(t0)                  # vpn2 = 1

    # low identity map tree
    li t0, L1_LOW
    li t1, ((L0_LOW >> 12) << 10) | PTE_TABLE
    sd t1, 0(t0)

    li t0, L0_LOW
    li t1, (0 << 10) | PTE_CODE
    sd t1, 0(t0)                  # vpn0 = 0 -> code page @ phys 0x0000
    li t1, (2 << 10) | PTE_DATA
    sd t1, 16(t0)                 # vpn0 = 2 -> data/result page @ phys 0x2000

    # aliased map tree under vpn2 = 1
    li t0, L1_ALIAS
    li t1, ((L0_ALIAS >> 12) << 10) | PTE_TABLE
    sd t1, 0(t0)

    li t0, L0_ALIAS
    li t1, (0 << 10) | PTE_CODE
    sd t1, 0(t0)                  # 0x4000_0000 -> phys 0x0000
    li t1, (2 << 10) | PTE_DATA
    sd t1, 8(t0)                  # 0x4000_1000 -> phys 0x2000

    la t0, m_trap_handler
    csrw mtvec, t0
    la t0, s_trap_handler
    csrw stvec, t0

    li t0, MEDELEG_PAGE_FAULTS
    csrw medeleg, t0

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

    li t6, STATUS_ADDR
    li t5, 1
    sd t5, 0(t6)

    # DTLB / translated data access smoke
    li t0, DATA_ALIAS_BASE
    ld t1, 16(t0)
    li t2, 0x1122334455667788
    bne t1, t2, fail

    li t5, 2
    sd t5, 0(t6)

    li t2, 0xa5a5a5a55a5a5a5a
    sd t2, 24(t0)
    ld t3, 24(t0)
    bne t2, t3, fail

    li t5, 3
    sd t5, 0(t6)

    # ITLB / translated fetch smoke
    li t0, CODE_ALIAS_BASE
    la t1, mapped_func
    li t2, 4095
    and t1, t1, t2
    add t0, t0, t1
    jalr ra, t0, 0
    li t1, 0x12345678
    bne a0, t1, fail

    li t5, 4
    sd t5, 0(t6)

    # fault on unmapped alias page, S-mode trap handler returns to after_fault
    li t0, BAD_ALIAS_BASE
    ld t1, 0(t0)
    j fail

after_fault:
    li t0, RESULT_ADDR
    li t1, 1
    sd t1, 0(t0)
1:  j 1b

mapped_func:
    li a0, 0x12345678
    ret

s_trap_handler:
    csrr t0, scause
    li t1, 13
    bne t0, t1, fail

    li t2, TRAPCNT_ADDR
    ld t3, 0(t2)
    addi t3, t3, 1
    sd t3, 0(t2)

    la t4, after_fault
    csrw sepc, t4
    sret

m_trap_handler:
fail:
    li t0, RESULT_ADDR
    li t1, 0xdead
    sd t1, 0(t0)
2:  j 2b
