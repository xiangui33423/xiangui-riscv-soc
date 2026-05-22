.option norvc
.section .text.start
.globl _start

.equ HOST_STATUS_ADDR,  0x60020000
.equ UART_BASE,         0x60000000
.equ CLINT_BASE,        0x60040000
.equ CLINT_MTIMECMP,    (CLINT_BASE + 0x4000)
.equ CLINT_MTIME,       (CLINT_BASE + 0xBFF8)

.equ UART_THR,          0x00
.equ UART_IER,          0x04
.equ UART_FCR,          0x08
.equ UART_LCR,          0x0c
.equ UART_MCR,          0x10
.equ UART_LSR,          0x14
.equ UART_SCR,          0x1c
.equ UART_LCR_DLAB,     0x80
.equ UART_LSR_THRE,     0x20

.equ SBI_EID_BASE,      0x10
.equ SBI_EID_TIME,      0x54494D45
.equ SBI_EID_HSM,       0x48534D
.equ SBI_LEGACY_SET_TIMER,      0x0
.equ SBI_LEGACY_CONSOLE_PUTCHAR,0x1

.equ SBI_SUCCESS,       0
.equ SBI_ERR_NOT_SUPP, -2
.equ SBI_ERR_INVALID_PARAM, -3
.equ SBI_ERR_ALREADY_AVAILABLE, -6
.equ SBI_SPEC_VERSION,  0x02000000
.equ SBI_IMPL_ID,       1
.equ SBI_IMPL_VER,      1
.equ SBI_HSM_HART_START,      0
.equ SBI_HSM_HART_STOP,       1
.equ SBI_HSM_HART_GET_STATUS, 2
.equ SBI_HSM_HART_SUSPEND,    3
.equ SBI_HSM_STATE_STARTED,   0
.equ FDT_MAGIC,         0xd00dfeed
.equ FDT_BEGIN_NODE,    1

.include "software/minimal_linux_dtb.inc"

.equ MSTATUS_MPP_MASK,  0x1800
.equ MSTATUS_MPP_S,     0x0800
.equ MIDELEG_STIP,      0x20
.equ SIE_STIE,          0x20
.equ SSTATUS_SIE,       0x2

.equ FRAME_SIZE,        256
.equ OFF_RA,            0
.equ OFF_GP,            8
.equ OFF_TP,            16
.equ OFF_T0,            24
.equ OFF_T1,            32
.equ OFF_T2,            40
.equ OFF_S0,            48
.equ OFF_S1,            56
.equ OFF_A0,            64
.equ OFF_A1,            72
.equ OFF_A2,            80
.equ OFF_A3,            88
.equ OFF_A4,            96
.equ OFF_A5,            104
.equ OFF_A6,            112
.equ OFF_A7,            120
.equ OFF_S2,            128
.equ OFF_S3,            136
.equ OFF_S4,            144
.equ OFF_S5,            152
.equ OFF_S6,            160
.equ OFF_S7,            168
.equ OFF_S8,            176
.equ OFF_S9,            184
.equ OFF_S10,           192
.equ OFF_S11,           200
.equ OFF_T3,            208
.equ OFF_T4,            216
.equ OFF_T5,            224
.equ OFF_T6,            232

_start:
    la sp, __stack_top

    jal ra, uart8250_init_early

    la t0, fw_flag
    sd zero, 0(t0)
    sd zero, 8(t0)

    la t0, m_trap_entry
    csrw mtvec, t0
    la t0, s_trap_entry
    csrw stvec, t0

    li t0, MIDELEG_STIP
    csrw mideleg, t0

    csrr t0, mstatus
    li t1, MSTATUS_MPP_MASK
    not t1, t1
    and t0, t0, t1
    li t1, MSTATUS_MPP_S
    or t0, t0, t1
    csrw mstatus, t0

    li a0, 0
    la a1, fw_dtb
    la t0, s_mode_payload
    csrw mepc, t0
    mret

s_mode_payload:
    mv s2, a0
    mv s3, a1

    bnez s2, fail
    la t0, fw_dtb
    bne s3, t0, fail

    mv a0, s3
    jal ra, read_be32
    li t0, FDT_MAGIC
    bne a0, t0, fail

    addi a0, s3, 4
    jal ra, read_be32
    mv s4, a0
    li t0, FDT_TOTALSIZE
    bne s4, t0, fail

    addi a0, s3, 8
    jal ra, read_be32
    mv s5, a0
    li t0, FDT_OFF_STRUCT
    bne s5, t0, fail

    addi a0, s3, 12
    jal ra, read_be32
    mv s6, a0
    li t0, FDT_OFF_STRINGS
    bne s6, t0, fail

    addi a0, s3, 16
    jal ra, read_be32
    li t0, 40
    bne a0, t0, fail

    addi a0, s3, 20
    jal ra, read_be32
    li t0, FDT_VERSION
    bne a0, t0, fail

    addi a0, s3, 24
    jal ra, read_be32
    li t0, FDT_LAST_COMP_VER
    bne a0, t0, fail

    addi a0, s3, 28
    jal ra, read_be32
    li t0, FDT_BOOT_CPUID_PHYS
    bne a0, t0, fail

    add a0, s3, s5
    jal ra, read_be32
    li t0, FDT_BEGIN_NODE
    bne a0, t0, fail

    addi a0, s3, 32
    jal ra, read_be32
    li t0, FDT_SIZE_STRINGS
    bne a0, t0, fail

    addi a0, s3, 36
    jal ra, read_be32
    li t0, FDT_SIZE_STRUCT
    bne a0, t0, fail

    add t0, s3, s6
    lbu t1, 0(t0)
    li t2, 'c'
    bne t1, t2, fail
    lbu t1, 1(t0)
    li t2, 'o'
    bne t1, t2, fail
    lbu t1, 2(t0)
    li t2, 'm'
    bne t1, t2, fail
    lbu t1, 3(t0)
    li t2, 'p'
    bne t1, t2, fail
    lbu t1, 4(t0)
    li t2, 'a'
    bne t1, t2, fail
    lbu t1, 5(t0)
    li t2, 't'
    bne t1, t2, fail
    lbu t1, 6(t0)
    li t2, 'i'
    bne t1, t2, fail
    lbu t1, 7(t0)
    li t2, 'b'
    bne t1, t2, fail
    lbu t1, 8(t0)
    li t2, 'l'
    bne t1, t2, fail
    lbu t1, 9(t0)
    li t2, 'e'
    bne t1, t2, fail
    lbu t1, 10(t0)
    bnez t1, fail

    mv a0, s3
    call opensbi_dtb_validate_platform
    bnez a0, fail_with_code

    la t0, fw_status
    li t1, 1
    sd t1, 0(t0)

    # SBI BASE: get_spec_version
    li a6, 0
    li a7, SBI_EID_BASE
    ecall
    bnez a0, fail
    li t0, SBI_SPEC_VERSION
    bne a1, t0, fail

    # SBI BASE: probe TIME extension
    li a0, SBI_EID_TIME
    li a6, 3
    li a7, SBI_EID_BASE
    ecall
    bnez a0, fail
    li t0, 1
    bne a1, t0, fail

    # SBI BASE: probe unknown extension should be 0
    li a0, 0x12345678
    li a6, 3
    li a7, SBI_EID_BASE
    ecall
    bnez a0, fail
    bnez a1, fail

#ifdef OPENSBI_HSM_SMOKE
    # SBI BASE: probe HSM extension
    li a0, SBI_EID_HSM
    li a6, 3
    li a7, SBI_EID_BASE
    ecall
    bnez a0, fail
    li t0, 1
    bne a1, t0, fail

    # SBI HSM: hart_get_status(self) -> STARTED
    li a0, 0
    li a6, SBI_HSM_HART_GET_STATUS
    li a7, SBI_EID_HSM
    ecall
    bnez a0, fail
    li t0, SBI_HSM_STATE_STARTED
    bne a1, t0, fail

    # SBI HSM: hart_get_status(invalid hart) -> INVALID_PARAM
    li a0, 1
    li a6, SBI_HSM_HART_GET_STATUS
    li a7, SBI_EID_HSM
    ecall
    li t0, SBI_ERR_INVALID_PARAM
    bne a0, t0, fail
    bnez a1, fail

    # SBI HSM: hart_start(self) -> ALREADY_AVAILABLE
    li a0, 0
    la a1, s_mode_payload
    li a2, 0x1234
    li a6, SBI_HSM_HART_START
    li a7, SBI_EID_HSM
    ecall
    li t0, SBI_ERR_ALREADY_AVAILABLE
    bne a0, t0, fail
    bnez a1, fail
#endif

    # Legacy console putchar via M-mode firmware
    li a0, 'S'
    li a7, SBI_LEGACY_CONSOLE_PUTCHAR
    ecall
    li a0, 'B'
    li a7, SBI_LEGACY_CONSOLE_PUTCHAR
    ecall
    li a0, 'I'
    li a7, SBI_LEGACY_CONSOLE_PUTCHAR
    ecall
    li a0, '\n'
    li a7, SBI_LEGACY_CONSOLE_PUTCHAR
    ecall

    # SBI TIME: set_timer
    li t0, CLINT_MTIME
    lwu t1, 0(t0)             # mtime low
    addi t1, t1, 128
    mv a0, t1
    li a6, 0
    li a7, SBI_EID_TIME
    ecall
    bnez a0, fail

    li t0, SIE_STIE
    csrs sie, t0
    li t0, SSTATUS_SIE
    csrs sstatus, t0

wait_irq:
    la t0, fw_status
    li t1, 2
    sd t1, 0(t0)

    la t0, fw_flag
    ld t1, 0(t0)
    beqz t1, wait_irq

    li t0, HOST_STATUS_ADDR
    li t1, 1
    sw t1, 0(t0)
1:  j 1b

fail:
    li t0, HOST_STATUS_ADDR
    li t1, 2
    sw t1, 0(t0)
2:  j 2b

fail_with_code:
    li t0, HOST_STATUS_ADDR
    sw a0, 0(t0)
3:  j 3b

uart8250_init_early:
    li t0, UART_BASE
    sw zero, UART_IER(t0)
    li t1, UART_LCR_DLAB
    sw t1, UART_LCR(t0)
    li t1, 54
    sw t1, UART_THR(t0)       # DLL when DLAB=1
    sw zero, UART_IER(t0)     # DLM when DLAB=1
    li t1, 3
    sw t1, UART_LCR(t0)
    li t1, 1
    sw t1, UART_FCR(t0)
    sw zero, UART_MCR(t0)
    sw zero, UART_SCR(t0)
    ret

read_be32:
    lbu t0, 0(a0)
    lbu t1, 1(a0)
    lbu t2, 2(a0)
    lbu t3, 3(a0)
    slli t0, t0, 24
    slli t1, t1, 16
    slli t2, t2, 8
    or t0, t0, t1
    or t0, t0, t2
    or a0, t0, t3
    ret

m_trap_entry:
    addi sp, sp, -FRAME_SIZE
    sd ra,   OFF_RA(sp)
    sd gp,   OFF_GP(sp)
    sd tp,   OFF_TP(sp)
    sd t0,   OFF_T0(sp)
    sd t1,   OFF_T1(sp)
    sd t2,   OFF_T2(sp)
    sd s0,   OFF_S0(sp)
    sd s1,   OFF_S1(sp)
    sd a0,   OFF_A0(sp)
    sd a1,   OFF_A1(sp)
    sd a2,   OFF_A2(sp)
    sd a3,   OFF_A3(sp)
    sd a4,   OFF_A4(sp)
    sd a5,   OFF_A5(sp)
    sd a6,   OFF_A6(sp)
    sd a7,   OFF_A7(sp)
    sd s2,   OFF_S2(sp)
    sd s3,   OFF_S3(sp)
    sd s4,   OFF_S4(sp)
    sd s5,   OFF_S5(sp)
    sd s6,   OFF_S6(sp)
    sd s7,   OFF_S7(sp)
    sd s8,   OFF_S8(sp)
    sd s9,   OFF_S9(sp)
    sd s10,  OFF_S10(sp)
    sd s11,  OFF_S11(sp)
    sd t3,   OFF_T3(sp)
    sd t4,   OFF_T4(sp)
    sd t5,   OFF_T5(sp)
    sd t6,   OFF_T6(sp)

    csrr t0, mcause
    li t1, 9
    bne t0, t1, m_unexpected

    ld t0, OFF_A7(sp)
    li t1, SBI_EID_BASE
    beq t0, t1, m_handle_base
    li t1, SBI_EID_TIME
    beq t0, t1, m_handle_time
    li t1, SBI_EID_HSM
    beq t0, t1, m_handle_hsm
    li t1, SBI_LEGACY_SET_TIMER
    beq t0, t1, m_handle_time
    li t1, SBI_LEGACY_CONSOLE_PUTCHAR
    beq t0, t1, m_handle_console_putchar

    li t0, SBI_ERR_NOT_SUPP
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_handle_base:
    ld t0, OFF_A6(sp)
    beqz t0, m_base_get_spec_version
    li t1, 1
    beq t0, t1, m_base_get_impl_id
    li t1, 2
    beq t0, t1, m_base_get_impl_version
    li t1, 3
    beq t0, t1, m_base_probe_ext
    li t1, 4
    beq t0, t1, m_base_get_mvendorid
    li t1, 5
    beq t0, t1, m_base_get_marchid
    li t1, 6
    beq t0, t1, m_base_get_mimpid
    li t0, SBI_ERR_NOT_SUPP
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_base_get_spec_version:
    li t0, SBI_SUCCESS
    li t1, SBI_SPEC_VERSION
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_base_get_impl_id:
    li t0, SBI_SUCCESS
    li t1, SBI_IMPL_ID
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_base_get_impl_version:
    li t0, SBI_SUCCESS
    li t1, SBI_IMPL_VER
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_base_probe_ext:
    ld t0, OFF_A0(sp)
    li t1, SBI_EID_BASE
    beq t0, t1, m_probe_yes
    li t1, SBI_EID_TIME
    beq t0, t1, m_probe_yes
    li t1, SBI_EID_HSM
    beq t0, t1, m_probe_yes
    li t1, SBI_LEGACY_CONSOLE_PUTCHAR
    beq t0, t1, m_probe_yes
    li t0, SBI_SUCCESS
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_probe_yes:
    li t0, SBI_SUCCESS
    li t1, 1
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_base_get_mvendorid:
    csrr t1, mvendorid
    li t0, SBI_SUCCESS
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_base_get_marchid:
    csrr t1, marchid
    li t0, SBI_SUCCESS
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_base_get_mimpid:
    csrr t1, mimpid
    li t0, SBI_SUCCESS
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_handle_console_putchar:
    ld t0, OFF_A0(sp)
    li t1, UART_BASE
1:
    lw t2, UART_LSR(t1)
    andi t2, t2, UART_LSR_THRE
    beqz t2, 1b
    sw t0, UART_THR(t1)
    li t0, SBI_SUCCESS
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_handle_time:
    ld t0, OFF_A0(sp)
    srli t2, t0, 32
    li t1, CLINT_MTIMECMP
    li t3, -1
    sw t3, 0(t1)
    sw t2, 4(t1)
    sw t0, 0(t1)
    li t0, SBI_SUCCESS
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_handle_hsm:
    ld t0, OFF_A6(sp)
    li t1, SBI_HSM_HART_START
    beq t0, t1, m_hsm_hart_start
    li t1, SBI_HSM_HART_GET_STATUS
    beq t0, t1, m_hsm_hart_get_status
    j m_hsm_not_supported

m_hsm_hart_start:
    ld t0, OFF_A0(sp)
    bnez t0, m_hsm_invalid_param
    li t0, SBI_ERR_ALREADY_AVAILABLE
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_hsm_hart_get_status:
    ld t0, OFF_A0(sp)
    bnez t0, m_hsm_invalid_param
    li t0, SBI_SUCCESS
    li t1, SBI_HSM_STATE_STARTED
    sd t0, OFF_A0(sp)
    sd t1, OFF_A1(sp)
    j m_return_from_ecall

m_hsm_invalid_param:
    li t0, SBI_ERR_INVALID_PARAM
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_hsm_not_supported:
    li t0, SBI_ERR_NOT_SUPP
    sd t0, OFF_A0(sp)
    sd zero, OFF_A1(sp)
    j m_return_from_ecall

m_unexpected:
    addi sp, sp, FRAME_SIZE
    j fail

m_return_from_ecall:
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0

    ld ra,   OFF_RA(sp)
    ld gp,   OFF_GP(sp)
    ld tp,   OFF_TP(sp)
    ld t0,   OFF_T0(sp)
    ld t1,   OFF_T1(sp)
    ld t2,   OFF_T2(sp)
    ld s0,   OFF_S0(sp)
    ld s1,   OFF_S1(sp)
    ld a0,   OFF_A0(sp)
    ld a1,   OFF_A1(sp)
    ld a2,   OFF_A2(sp)
    ld a3,   OFF_A3(sp)
    ld a4,   OFF_A4(sp)
    ld a5,   OFF_A5(sp)
    ld a6,   OFF_A6(sp)
    ld a7,   OFF_A7(sp)
    ld s2,   OFF_S2(sp)
    ld s3,   OFF_S3(sp)
    ld s4,   OFF_S4(sp)
    ld s5,   OFF_S5(sp)
    ld s6,   OFF_S6(sp)
    ld s7,   OFF_S7(sp)
    ld s8,   OFF_S8(sp)
    ld s9,   OFF_S9(sp)
    ld s10,  OFF_S10(sp)
    ld s11,  OFF_S11(sp)
    ld t3,   OFF_T3(sp)
    ld t4,   OFF_T4(sp)
    ld t5,   OFF_T5(sp)
    ld t6,   OFF_T6(sp)
    addi sp, sp, FRAME_SIZE
    mret

s_trap_entry:
    addi sp, sp, -FRAME_SIZE
    sd ra,   OFF_RA(sp)
    sd gp,   OFF_GP(sp)
    sd tp,   OFF_TP(sp)
    sd t0,   OFF_T0(sp)
    sd t1,   OFF_T1(sp)
    sd t2,   OFF_T2(sp)
    sd s0,   OFF_S0(sp)
    sd s1,   OFF_S1(sp)
    sd a0,   OFF_A0(sp)
    sd a1,   OFF_A1(sp)
    sd a2,   OFF_A2(sp)
    sd a3,   OFF_A3(sp)
    sd a4,   OFF_A4(sp)
    sd a5,   OFF_A5(sp)
    sd a6,   OFF_A6(sp)
    sd a7,   OFF_A7(sp)
    sd s2,   OFF_S2(sp)
    sd s3,   OFF_S3(sp)
    sd s4,   OFF_S4(sp)
    sd s5,   OFF_S5(sp)
    sd s6,   OFF_S6(sp)
    sd s7,   OFF_S7(sp)
    sd s8,   OFF_S8(sp)
    sd s9,   OFF_S9(sp)
    sd s10,  OFF_S10(sp)
    sd s11,  OFF_S11(sp)
    sd t3,   OFF_T3(sp)
    sd t4,   OFF_T4(sp)
    sd t5,   OFF_T5(sp)
    sd t6,   OFF_T6(sp)

    csrr t0, scause
    li t1, 0x8000000000000005
    bne t0, t1, s_unexpected

    la t0, fw_flag
    li t1, 1
    sd t1, 0(t0)

    li t0, SIE_STIE
    csrc sie, t0

    ld ra,   OFF_RA(sp)
    ld gp,   OFF_GP(sp)
    ld tp,   OFF_TP(sp)
    ld t0,   OFF_T0(sp)
    ld t1,   OFF_T1(sp)
    ld t2,   OFF_T2(sp)
    ld s0,   OFF_S0(sp)
    ld s1,   OFF_S1(sp)
    ld a0,   OFF_A0(sp)
    ld a1,   OFF_A1(sp)
    ld a2,   OFF_A2(sp)
    ld a3,   OFF_A3(sp)
    ld a4,   OFF_A4(sp)
    ld a5,   OFF_A5(sp)
    ld a6,   OFF_A6(sp)
    ld a7,   OFF_A7(sp)
    ld s2,   OFF_S2(sp)
    ld s3,   OFF_S3(sp)
    ld s4,   OFF_S4(sp)
    ld s5,   OFF_S5(sp)
    ld s6,   OFF_S6(sp)
    ld s7,   OFF_S7(sp)
    ld s8,   OFF_S8(sp)
    ld s9,   OFF_S9(sp)
    ld s10,  OFF_S10(sp)
    ld s11,  OFF_S11(sp)
    ld t3,   OFF_T3(sp)
    ld t4,   OFF_T4(sp)
    ld t5,   OFF_T5(sp)
    ld t6,   OFF_T6(sp)
    addi sp, sp, FRAME_SIZE
    sret

s_unexpected:
    addi sp, sp, FRAME_SIZE
    j fail

.section .bss
.align 3
fw_flag:
    .dword 0
fw_status:
    .dword 0

.section .rodata
.align 3
fw_dtb:
    .incbin "software/minimal_linux.dtb"
