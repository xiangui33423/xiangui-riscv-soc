.section .text
.globl fw_enter_smode
.globl s_trap_entry

.equ HOST_STATUS_ADDR, 0x60020000
.equ HOST_FAIL_CODE,   0x000000EE
.equ MSTATUS_MPP_MASK, 0x1800
.equ MSTATUS_MPP_S,    0x0800

fw_enter_smode:
    csrr t0, mstatus
    li t1, MSTATUS_MPP_MASK
    not t1, t1
    and t0, t0, t1
    li t1, MSTATUS_MPP_S
    or t0, t0, t1
    csrw mstatus, t0
    csrw mepc, a0
    mv a0, a1
    mv a1, a2
    mret

s_trap_entry:
    li t0, HOST_STATUS_ADDR
    li t1, HOST_FAIL_CODE
    sw t1, 0(t0)
1:
    j 1b
