#include "platform/csr.h"
#include "platform/hsm_boot.h"
#include "platform/host.h"
#include "platform/mailbox.h"
#include "platform/mailbox_ipi.h"
#include "platform/plic.h"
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

#define CAUSE_SUPERVISOR_ECALL  9ull

#define SHARED_BASE             0x00000000800f0000ull
#define SHARED_SLOT_PHASE       0u
#define SHARED_SLOT_W0          1u
#define SHARED_SLOT_W1          2u
#define SHARED_SLOT_W2          3u
#define SHARED_SLOT_W3          4u
#define SHARED_SLOT_SUM         5u
#define SHARED_SLOT_ACK         6u
#define SHARED_SLOT_DONE0       7u
#define SHARED_SLOT_DONE1       8u

#define PHASE_IDLE              0ull
#define PHASE_DATA_READY        1ull
#define PHASE_SUM_READY         2ull
#define PHASE_ACK_READY         3ull

#define W0_VAL                  0x1111222233334444ull
#define W1_VAL                  0x0102030405060708ull
#define W2_VAL                  0x0f0e0d0c0b0a0908ull
#define W3_VAL                  0x5555aaaacccc3333ull
#define EXPECT_SUM              (W0_VAL + W1_VAL + W2_VAL + W3_VAL)
#define ACK_TOKEN               (EXPECT_SUM ^ 0x5a5aa5a5f0f00f0full)
#define SHM_OPAQUE_TOKEN        0x8877665544332211ull

static volatile u64 secondary_start_addr_q = 0ull;
static volatile u64 secondary_opaque_q = 0ull;
static volatile u32 secondary_start_pending_q = 0u;

static inline void csr_write_stvec(u64 value) {
    __asm__ volatile ("csrw stvec, %0" :: "r"(value));
}

static inline volatile u32 *mmio32(u64 addr) {
    return (volatile u32 *)(unsigned long)addr;
}

static inline volatile u64 *shared64(u32 slot) {
    return (volatile u64 *)(unsigned long)(SHARED_BASE + ((u64)slot << 3));
}

static inline void shared_write64(u32 slot, u64 value) {
    *shared64(slot) = value;
    cpu_fence_rw_rw();
}

static inline u64 shared_read64(u32 slot) {
    cpu_fence_rw_rw();
    return *shared64(slot);
}

static void fw_fail(u32 code) {
    hsm_boot_write_error(code);
    host_fail(code);
    for (;;) {
    }
}

static void advance_mepc(void) {
    csr_write_mepc(csr_read_mepc() + 4ull);
}

static void frame_set_a0_a1(fw_trap_frame_t *tf, u64 a0, u64 a1) {
    tf->a0 = a0;
    tf->a1 = a1;
}

static void uart_putchar(u64 ch) {
    while ((*mmio32(UART_BASE + UART_LSR) & UART_LSR_THRE) == 0u) {
    }
    *mmio32(UART_BASE + UART_THR) = (u32)ch;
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
    } else if (tf->a6 == SBI_BASE_PROBE_EXTENSION) {
        u64 probe = tf->a0;
        u64 supported = 0ull;

        if (probe == SBI_EID_BASE || probe == SBI_EID_HSM || probe == SBI_LEGACY_CONSOLE_PUTCHAR)
            supported = 1ull;
        frame_set_a0_a1(tf, SBI_SUCCESS, supported);
    } else {
        frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    }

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
        if (tf->a1 == 0ull) {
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
    u64 hartid = csr_read_mhartid();
    u64 cause = csr_read_mcause();

    if (hartid == NOC_HSM_PRIMARY_HARTID && cause == CAUSE_SUPERVISOR_ECALL) {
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
        return;
    }

    if (hartid == NOC_HSM_SECONDARY_HARTID && cause == CSR_MCAUSE_MEI) {
        mailbox_ipi_packet_t packet;
        u32 source_id = 0u;

        if (!mailbox_ipi_claim_plic_m(cause, &packet, &source_id))
            fw_fail(0x31u);
        if (source_id != PLIC_SOURCE_MAILBOX ||
            packet.packet.src != NOC_HSM_PRIMARY_NODE_ADDR ||
            !ipi_message_matches(packet.msg, IPI_TYPE_HSM_START, NOC_HSM_START_SEQ, NOC_HSM_START_TOKEN))
            fw_fail(0x32u);
        if (hsm_boot_state() != HSM_BOOT_STATE_START_PENDING)
            fw_fail(0x33u);

        hsm_boot_record_message(packet.packet.data);
        secondary_start_addr_q = hsm_boot_read_start_addr();
        secondary_opaque_q = hsm_boot_read_opaque();
        hsm_boot_write_observed_start_addr(secondary_start_addr_q);
        hsm_boot_write_observed_opaque(secondary_opaque_q);
        secondary_start_pending_q = 1u;
        return;
    }

    fw_fail(0x3eu);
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

static void sbi_console_putchar(u32 ch) {
    (void)sbi_call(SBI_LEGACY_CONSOLE_PUTCHAR, 0ull, (u64)ch, 0ull, 0ull);
}

static void s_mode_fail(u32 code) {
    hsm_boot_write_error(code);
    host_fail(code);
    for (;;) {
    }
}

__attribute__((noreturn)) static void s_mode_secondary_entry(u64 hartid, u64 opaque) {
    if (hartid != NOC_HSM_SECONDARY_HARTID || opaque != SHM_OPAQUE_TOKEN)
        s_mode_fail(0x41u);

    hsm_boot_publish_state(HSM_BOOT_STATE_ONLINE);

    while (shared_read64(SHARED_SLOT_PHASE) != PHASE_DATA_READY) {
    }

    if (shared_read64(SHARED_SLOT_W0) != W0_VAL ||
        shared_read64(SHARED_SLOT_W1) != W1_VAL ||
        shared_read64(SHARED_SLOT_W2) != W2_VAL ||
        shared_read64(SHARED_SLOT_W3) != W3_VAL)
        s_mode_fail(0x42u);

    shared_write64(SHARED_SLOT_SUM,
                   shared_read64(SHARED_SLOT_W0) +
                   shared_read64(SHARED_SLOT_W1) +
                   shared_read64(SHARED_SLOT_W2) +
                   shared_read64(SHARED_SLOT_W3));
    shared_write64(SHARED_SLOT_PHASE, PHASE_SUM_READY);

    while (shared_read64(SHARED_SLOT_PHASE) != PHASE_ACK_READY) {
    }

    if (shared_read64(SHARED_SLOT_ACK) != ACK_TOKEN)
        s_mode_fail(0x43u);

    shared_write64(SHARED_SLOT_DONE1, 1ull);
    host_pass();
    for (;;) {
    }
}

__attribute__((noreturn)) static void s_mode_primary_entry(u64 hartid, u64 opaque) {
    sbi_ret_t ret;
    u32 timeout;
    u64 secondary_entry = (u64)(unsigned long)s_mode_secondary_entry;

    if (hartid != NOC_HSM_PRIMARY_HARTID || opaque != 0ull)
        s_mode_fail(0x51u);

    ret = sbi_call(SBI_EID_BASE, SBI_BASE_GET_SPEC_VERSION, 0ull, 0ull, 0ull);
    if (ret.error != SBI_SUCCESS || ret.value != SBI_SPEC_VERSION)
        s_mode_fail(0x52u);
    ret = sbi_call(SBI_EID_BASE, SBI_BASE_PROBE_EXTENSION, SBI_EID_HSM, 0ull, 0ull);
    if (ret.error != SBI_SUCCESS || ret.value != 1ull)
        s_mode_fail(0x53u);

    shared_write64(SHARED_SLOT_PHASE, PHASE_IDLE);
    shared_write64(SHARED_SLOT_W0, 0ull);
    shared_write64(SHARED_SLOT_W1, 0ull);
    shared_write64(SHARED_SLOT_W2, 0ull);
    shared_write64(SHARED_SLOT_W3, 0ull);
    shared_write64(SHARED_SLOT_SUM, 0ull);
    shared_write64(SHARED_SLOT_ACK, 0ull);
    shared_write64(SHARED_SLOT_DONE0, 0ull);
    shared_write64(SHARED_SLOT_DONE1, 0ull);

    for (timeout = 0u; timeout < 1000000u; ++timeout) {
        ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_GET_STATUS, NOC_HSM_SECONDARY_HARTID, 0ull, 0ull);
        if (ret.error == SBI_SUCCESS && ret.value == SBI_HSM_STATE_STOPPED)
            break;
    }
    if (timeout == 1000000u)
        s_mode_fail(0x54u);

    ret = sbi_call(SBI_EID_HSM, SBI_HSM_HART_START,
                   NOC_HSM_SECONDARY_HARTID, secondary_entry, SHM_OPAQUE_TOKEN);
    if (ret.error != SBI_SUCCESS || ret.value != 0ull)
        s_mode_fail(0x55u);

    for (timeout = 0u; timeout < 1000000u; ++timeout) {
        if (hsm_boot_state() == HSM_BOOT_STATE_ONLINE)
            break;
    }
    if (timeout == 1000000u)
        s_mode_fail(0x56u);

    shared_write64(SHARED_SLOT_W0, W0_VAL);
    shared_write64(SHARED_SLOT_W1, W1_VAL);
    shared_write64(SHARED_SLOT_W2, W2_VAL);
    shared_write64(SHARED_SLOT_W3, W3_VAL);
    shared_write64(SHARED_SLOT_PHASE, PHASE_DATA_READY);

    while (shared_read64(SHARED_SLOT_PHASE) != PHASE_SUM_READY) {
    }

    if (shared_read64(SHARED_SLOT_SUM) != EXPECT_SUM)
        s_mode_fail(0x57u);

    shared_write64(SHARED_SLOT_ACK, ACK_TOKEN);
    shared_write64(SHARED_SLOT_DONE0, 1ull);
    shared_write64(SHARED_SLOT_PHASE, PHASE_ACK_READY);

    while (shared_read64(SHARED_SLOT_DONE1) != 1ull) {
    }

    sbi_console_putchar('D');
    sbi_console_putchar('R');
    sbi_console_putchar('A');
    sbi_console_putchar('M');
    sbi_console_putchar('\n');
    host_pass();
    for (;;) {
    }
}

int main(void) {
    u64 hartid = csr_read_mhartid();

    csr_write_mtvec((u64)(unsigned long)fw_m_trap_entry);
    csr_write_stvec((u64)(unsigned long)s_trap_entry);

    if (hartid == NOC_HSM_PRIMARY_HARTID) {
        mailbox_ipi_init(NOC_HSM_SECONDARY_NODE_ADDR, 0);
        hsm_boot_write_error(0u);
        hsm_boot_write_target_hart(0u);
        hsm_boot_write_start_addr(0ull);
        hsm_boot_write_opaque(0ull);
        hsm_boot_write_observed_start_addr(0ull);
        hsm_boot_write_observed_opaque(0ull);
        fw_enter_smode((void *)s_mode_primary_entry, hartid, 0ull);
    }

    if (hartid == NOC_HSM_SECONDARY_HARTID) {
        mailbox_ipi_init(NOC_HSM_PRIMARY_NODE_ADDR, 1);
        plic_init_mailbox_m();
        hsm_boot_publish_state(HSM_BOOT_STATE_PARKED);
        csr_set_mie(CSR_MIE_MEIE);
        csr_set_mstatus(CSR_MSTATUS_MIE);

        while (secondary_start_pending_q == 0u) {
        }

        mailbox_disable_irq();
        hsm_boot_publish_state(HSM_BOOT_STATE_STARTED);
        fw_enter_smode((void *)(unsigned long)secondary_start_addr_q, hartid, secondary_opaque_q);
    }

    fw_fail(0x61u);
    return 0;
}
