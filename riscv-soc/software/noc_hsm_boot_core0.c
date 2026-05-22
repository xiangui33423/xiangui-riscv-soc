#include "platform/csr.h"
#include "platform/host.h"
#include "platform/hsm_boot.h"
#include "platform/mailbox_ipi.h"
#include "platform/plic.h"
#include "platform/trap.h"
#include "platform/types.h"

#define NODE5_ADDR      0x11u
#define BOOT_SEQ        1u
#define BOOT_TOKEN      0x55AAu
#define ONLINE_SEQ      2u
#define ONLINE_TOKEN    0xBEEFu
#define PING_VALUE      0x1234ABCDu

static volatile u32 irq_count = 0u;
static volatile u32 irq_src = 0u;
static volatile u32 irq_source_id = 0u;
static volatile u64 irq_cause = 0u;
static volatile ipi_message_t irq_msg;

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval) {
    mailbox_ipi_packet_t packet;
    u32 source_id = 0u;

    (void)epc;
    (void)tval;

    irq_cause = cause;
    if (!mailbox_ipi_claim_plic_m(cause, &packet, &source_id)) {
        host_fail(0xF0u);
        for (;;) {
        }
    }

    irq_source_id = source_id;
    irq_src = packet.packet.src;
    irq_msg = packet.msg;
    irq_count++;
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    host_fail(0xF1u);
    for (;;) {
    }
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);
    mailbox_ipi_init(NODE5_ADDR, 1);
    plic_init_mailbox_m();
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);

    while (hsm_boot_state() != HSM_BOOT_STATE_PARKED) {
    }

    mailbox_ipi_send_message_blocking(hsm_boot_start_msg(BOOT_SEQ, BOOT_TOKEN));

    {
        u32 seen = irq_count;
        while (irq_count == seen) {
        }
    }

    if (irq_cause != CSR_MCAUSE_MEI ||
        irq_source_id != PLIC_SOURCE_MAILBOX ||
        irq_src != NODE5_ADDR ||
        !ipi_message_matches(irq_msg, IPI_TYPE_HSM_STARTED, BOOT_SEQ, BOOT_TOKEN) ||
        hsm_boot_state() != HSM_BOOT_STATE_STARTED) {
        host_fail(0x10u);
        for (;;) {
        }
    }

    hsm_boot_write_ping(PING_VALUE);
    mailbox_ipi_send_message_blocking(hsm_boot_ping_msg(ONLINE_SEQ, ONLINE_TOKEN));

    {
        u32 seen = irq_count;
        while (irq_count == seen) {
        }
    }

    if (irq_cause != CSR_MCAUSE_MEI ||
        irq_source_id != PLIC_SOURCE_MAILBOX ||
        irq_src != NODE5_ADDR ||
        !ipi_message_matches(irq_msg, IPI_TYPE_HSM_PONG, ONLINE_SEQ, ONLINE_TOKEN) ||
        hsm_boot_state() != HSM_BOOT_STATE_ONLINE ||
        hsm_boot_read_pong() != hsm_boot_make_pong(PING_VALUE)) {
        host_fail(0x20u);
        for (;;) {
        }
    }

    host_pass();
    for (;;) {
    }
}
