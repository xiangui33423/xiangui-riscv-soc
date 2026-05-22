#include "platform/host.h"
#include "platform/csr.h"
#include "platform/hsm_boot.h"
#include "platform/mailbox_ipi.h"
#include "platform/sbi_hsm.h"
#include "platform/types.h"

typedef struct fw_trap_frame {
    u64 ra;
    u64 sp;
    u64 gp;
    u64 tp;
    u64 t0;
    u64 t1;
    u64 t2;
    u64 s0;
    u64 s1;
    u64 a0;
    u64 a1;
    u64 a2;
    u64 a3;
    u64 a4;
    u64 a5;
    u64 a6;
    u64 a7;
    u64 s2;
    u64 s3;
    u64 s4;
    u64 s5;
    u64 s6;
    u64 s7;
    u64 s8;
    u64 s9;
    u64 s10;
    u64 s11;
    u64 t3;
    u64 t4;
    u64 t5;
    u64 t6;
} fw_trap_frame_t;

typedef struct sbi_ret {
    u64 error;
    u64 value;
} sbi_ret_t;

extern void fw_m_trap_entry(void);
extern void s_trap_entry(void);
extern void fw_enter_smode(void *entry, u64 arg0, u64 arg1);

#define UART_BASE               0x60000000ull
#define UART_THR                0x00u
#define UART_LSR                0x14u
#define UART_LSR_THRE           0x20u

#define MSTATUS_MPP_LSB         11u
#define MSTATUS_MPP_MASK        (3ull << MSTATUS_MPP_LSB)
#define MSTATUS_SIE             (1ull << 1)

#define CAUSE_SUPERVISOR_ECALL  9ull

static inline void csr_write_stvec(u64 value) {
    __asm__ volatile ("csrw stvec, %0" :: "r"(value));
}

static inline void csr_write_mstatus(u64 value) {
    __asm__ volatile ("csrw mstatus, %0" :: "r"(value));
}

static inline u64 csr_read_mstatus(void) {
    u64 value;
    __asm__ volatile ("csrr %0, mstatus" : "=r"(value));
    return value;
}

static inline volatile u32 *mmio32(u64 addr) {
    return (volatile u32 *)(unsigned long)addr;
}

static void fw_fail(u32 code) {
    host_fail(code);
    for (;;) {
    }
}

static void uart_putchar(u64 ch) {
    while ((*mmio32(UART_BASE + UART_LSR) & UART_LSR_THRE) == 0u) {
    }
    *mmio32(UART_BASE + UART_THR) = (u32)ch;
}

static void advance_mepc(void) {
    csr_write_mepc(csr_read_mepc() + 4ull);
}

static void frame_set_a0_a1(fw_trap_frame_t *tf, u64 a0, u64 a1) {
    tf->a0 = a0;
    tf->a1 = a1;
}

static u64 secondary_sbi_state(void) {
    u32 state = hsm_boot_state();

    if (state == HSM_BOOT_STATE_START_PENDING)
        return SBI_HSM_STATE_START_PENDING;
    if (state == HSM_BOOT_STATE_STARTED || state == HSM_BOOT_STATE_ONLINE)
        return SBI_HSM_STATE_STARTED;
    return SBI_HSM_STATE_STOPPED;
}

static void handle_sbi_base(fw_trap_frame_t *tf) {
    if (tf->a6 == SBI_BASE_GET_SPEC_VERSION) {
        frame_set_a0_a1(tf, SBI_SUCCESS, SBI_SPEC_VERSION);
        advance_mepc();
        return;
    }

    if (tf->a6 == SBI_BASE_PROBE_EXTENSION) {
        u64 probe = tf->a0;
        u64 supported = 0ull;
        if (probe == SBI_EID_BASE || probe == SBI_EID_HSM || probe == SBI_LEGACY_CONSOLE_PUTCHAR)
            supported = 1ull;
        frame_set_a0_a1(tf, SBI_SUCCESS, supported);
        advance_mepc();
        return;
    }

    frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    advance_mepc();
}

static void handle_sbi_hsm(fw_trap_frame_t *tf) {
    u64 hartid = tf->a0;

    if (tf->a6 == SBI_HSM_HART_GET_STATUS) {
        if (hartid == NOC_HSM_PRIMARY_HARTID)
            frame_set_a0_a1(tf, SBI_SUCCESS, SBI_HSM_STATE_STARTED);
        else if (hartid == NOC_HSM_SECONDARY_HARTID)
            frame_set_a0_a1(tf, SBI_SUCCESS, secondary_sbi_state());
        else
            frame_set_a0_a1(tf, SBI_ERR_INVALID_PARAM, 0ull);
        advance_mepc();
        return;
    }

    if (tf->a6 == SBI_HSM_HART_START) {
        if (hartid == NOC_HSM_PRIMARY_HARTID) {
            frame_set_a0_a1(tf, SBI_ERR_ALREADY_AVAILABLE, 0ull);
            advance_mepc();
            return;
        }
        if (hartid != NOC_HSM_SECONDARY_HARTID) {
            frame_set_a0_a1(tf, SBI_ERR_INVALID_PARAM, 0ull);
            advance_mepc();
            return;
        }
        if (tf->a1 == 0ull || tf->a1 != NOC_HSM_START_ADDR_TOKEN) {
            frame_set_a0_a1(tf, SBI_ERR_INVALID_ADDRESS, 0ull);
            advance_mepc();
            return;
        }
        if (secondary_sbi_state() != SBI_HSM_STATE_STOPPED) {
            frame_set_a0_a1(tf, SBI_ERR_ALREADY_AVAILABLE, 0ull);
            advance_mepc();
            return;
        }

        hsm_boot_write_target_hart((u32)hartid);
        hsm_boot_write_start_addr(tf->a1);
        hsm_boot_write_opaque(tf->a2);
        hsm_boot_write_observed_start_addr(0ull);
        hsm_boot_write_observed_opaque(0ull);
        hsm_boot_publish_state(HSM_BOOT_STATE_START_PENDING);
        mailbox_ipi_send_message_blocking(hsm_boot_start_msg(NOC_HSM_START_SEQ, NOC_HSM_START_TOKEN));
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        advance_mepc();
        return;
    }

    frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    advance_mepc();
}

void fw_m_trap_dispatch(fw_trap_frame_t *tf) {
    u64 cause = csr_read_mcause();

    if (cause != CAUSE_SUPERVISOR_ECALL)
        fw_fail(0xE1u);

    if (tf->a7 == SBI_EID_BASE) {
        handle_sbi_base(tf);
        return;
    }

    if (tf->a7 == SBI_EID_HSM) {
        handle_sbi_hsm(tf);
        return;
    }

    if (tf->a7 == SBI_LEGACY_CONSOLE_PUTCHAR) {
        uart_putchar(tf->a0);
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        advance_mepc();
        return;
    }

    frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    advance_mepc();
}

static inline sbi_ret_t sbi_call(u64 ext, u64 fid, u64 arg0, u64 arg1, u64 arg2) {
    register u64 a0 __asm__("a0") = arg0;
    register u64 a1 __asm__("a1") = arg1;
    register u64 a2 __asm__("a2") = arg2;
    register u64 a6 __asm__("a6") = fid;
    register u64 a7 __asm__("a7") = ext;
    sbi_ret_t ret;

    __asm__ volatile (
        "ecall"
        : "+r"(a0), "+r"(a1)
        : "r"(a2), "r"(a6), "r"(a7)
        : "a3", "a4", "a5", "memory");

    ret.error = a0;
    ret.value = a1;
    return ret;
}

static void s_mode_fail(u32 code) {
    host_fail(code);
    for (;;) {
    }
}

__attribute__((noreturn)) static void s_mode_payload(u64 hartid, u64 opaque) {
    u32 timeout;
    sbi_ret_t ret;

    if (hartid != NOC_HSM_PRIMARY_HARTID || opaque != 0ull)
        s_mode_fail(0x11u);

    ret = sbi_call(SBI_EID_BASE, SBI_BASE_GET_SPEC_VERSION, 0ull, 0ull, 0ull);
    if (ret.error != SBI_SUCCESS || ret.value != SBI_SPEC_VERSION)
        s_mode_fail(0x12u);

    ret = sbi_call(SBI_EID_BASE, SBI_BASE_PROBE_EXTENSION, SBI_EID_HSM, 0ull, 0ull);
    if (ret.error != SBI_SUCCESS || ret.value != 1ull)
        s_mode_fail(0x13u);

    ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_GET_STATUS, NOC_HSM_PRIMARY_HARTID, 0ull, 0ull);
    if (ret.error != SBI_SUCCESS || ret.value != SBI_HSM_STATE_STARTED)
        s_mode_fail(0x14u);

    for (timeout = 0u; timeout < 1000000u; ++timeout) {
        ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_GET_STATUS, NOC_HSM_SECONDARY_HARTID, 0ull, 0ull);
        if (ret.error == SBI_SUCCESS && ret.value == SBI_HSM_STATE_STOPPED)
            break;
    }
    if (timeout == 1000000u)
        s_mode_fail(0x15u);

    ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_START,
                   NOC_HSM_SECONDARY_HARTID, 0ull, NOC_HSM_OPAQUE_TOKEN);
    if (ret.error != SBI_ERR_INVALID_ADDRESS || ret.value != 0ull)
        s_mode_fail(0x16u);

    ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_START,
                   NOC_HSM_SECONDARY_HARTID, NOC_HSM_START_ADDR_TOKEN, NOC_HSM_OPAQUE_TOKEN);
    if (ret.error != SBI_SUCCESS || ret.value != 0ull)
        s_mode_fail(0x17u);

    ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_START,
                   NOC_HSM_SECONDARY_HARTID, NOC_HSM_START_ADDR_TOKEN, NOC_HSM_OPAQUE_TOKEN);
    if (ret.error != SBI_ERR_ALREADY_AVAILABLE || ret.value != 0ull)
        s_mode_fail(0x18u);

    for (timeout = 0u; timeout < 1000000u; ++timeout) {
        ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_GET_STATUS, NOC_HSM_SECONDARY_HARTID, 0ull, 0ull);
        if (ret.error == SBI_SUCCESS && ret.value == SBI_HSM_STATE_STARTED)
            break;
    }
    if (timeout == 1000000u)
        s_mode_fail(0x19u);

    for (timeout = 0u; timeout < 1000000u; ++timeout) {
        if (hsm_boot_state() == HSM_BOOT_STATE_ONLINE)
            break;
    }
    if (timeout == 1000000u)
        s_mode_fail(0x1Au);

    if (hsm_boot_read_target_hart() != (u32)NOC_HSM_SECONDARY_HARTID ||
        hsm_boot_read_start_addr() != NOC_HSM_START_ADDR_TOKEN ||
        hsm_boot_read_opaque() != NOC_HSM_OPAQUE_TOKEN ||
        hsm_boot_read_observed_start_addr() != NOC_HSM_START_ADDR_TOKEN ||
        hsm_boot_read_observed_opaque() != NOC_HSM_OPAQUE_TOKEN)
        s_mode_fail(0x1Bu);

    ret = sbi_call(SBI_LEGACY_CONSOLE_PUTCHAR, 0ull, 'H', 0ull, 0ull);
    if (ret.error != SBI_SUCCESS)
        s_mode_fail(0x1Cu);
    ret = sbi_call(SBI_LEGACY_CONSOLE_PUTCHAR, 0ull, 'S', 0ull, 0ull);
    if (ret.error != SBI_SUCCESS)
        s_mode_fail(0x1Du);
    ret = sbi_call(SBI_LEGACY_CONSOLE_PUTCHAR, 0ull, 'M', 0ull, 0ull);
    if (ret.error != SBI_SUCCESS)
        s_mode_fail(0x1Eu);
    ret = sbi_call(SBI_LEGACY_CONSOLE_PUTCHAR, 0ull, '\n', 0ull, 0ull);
    if (ret.error != SBI_SUCCESS)
        s_mode_fail(0x1Fu);

    host_pass();
    for (;;) {
    }
}

int main(void) {
    u64 mstatus;

    hsm_boot_publish_state(HSM_BOOT_STATE_RESET);
    hsm_boot_record_message(0u);
    hsm_boot_write_ping(0u);
    hsm_boot_write_pong(0u);
    hsm_boot_write_error(0u);
    hsm_boot_write_start_addr(0ull);
    hsm_boot_write_opaque(0ull);
    hsm_boot_write_observed_start_addr(0ull);
    hsm_boot_write_observed_opaque(0ull);
    hsm_boot_write_target_hart(0u);

    mailbox_ipi_init(NOC_HSM_SECONDARY_NODE_ADDR, 0);

    csr_write_mtvec((u64)(unsigned long)fw_m_trap_entry);
    csr_write_stvec((u64)(unsigned long)s_trap_entry);

    mstatus = csr_read_mstatus();
    mstatus &= ~MSTATUS_MPP_MASK;
    mstatus &= ~MSTATUS_SIE;
    csr_write_mstatus(mstatus);

    fw_enter_smode((void *)s_mode_payload, NOC_HSM_PRIMARY_HARTID, 0ull);
    return 0;
}
