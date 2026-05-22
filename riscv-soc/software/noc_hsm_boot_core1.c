#include "platform/csr.h"
#include "platform/host.h"
#include "platform/hsm_boot.h"
#include "platform/mailbox_ipi.h"
#include "platform/plic.h"
#include "platform/trap.h"
#include "platform/types.h"

#define NODE0_ADDR      0x00u
#define BOOT_SEQ        1u
#define BOOT_TOKEN      0x55AAu
#define ONLINE_SEQ      2u
#define ONLINE_TOKEN    0xBEEFu

static volatile u32 irq_count = 0u;
static volatile u32 online = 0u;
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
        hsm_boot_write_error(0xE0u);
        host_fail(0xF2u);
        for (;;) {
        }
    }

    irq_source_id = source_id;
    irq_src = packet.packet.src;
    irq_msg = packet.msg;
    irq_count++;
    hsm_boot_record_message(packet.packet.data);

    if (irq_src != NODE0_ADDR) {
        hsm_boot_write_error(0xE1u);
        host_fail(0xF3u);
        for (;;) {
        }
    }

    if (ipi_message_matches(packet.msg, IPI_TYPE_HSM_START, BOOT_SEQ, BOOT_TOKEN)) {
        hsm_boot_publish_state(HSM_BOOT_STATE_STARTED);
        mailbox_ipi_send_message_blocking(hsm_boot_started_msg(BOOT_SEQ, BOOT_TOKEN));
        return;
    }

    if (ipi_message_matches(packet.msg, IPI_TYPE_HSM_PING, ONLINE_SEQ, ONLINE_TOKEN)) {
        u32 pong = hsm_boot_make_pong(hsm_boot_read_ping());
        hsm_boot_write_pong(pong);
        hsm_boot_publish_state(HSM_BOOT_STATE_ONLINE);
        mailbox_ipi_send_message_blocking(hsm_boot_pong_msg(ONLINE_SEQ, ONLINE_TOKEN));
        online = 1u;
        return;
    }

    hsm_boot_write_error(0xE2u);
    host_fail(0xF4u);
    for (;;) {
    }
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    hsm_boot_write_error(0xE3u);
    host_fail(0xF5u);
    for (;;) {
    }
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);
    mailbox_ipi_init(NODE0_ADDR, 1);
    plic_init_mailbox_m();
    hsm_boot_publish_state(HSM_BOOT_STATE_PARKED);
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);

    while (online == 0u) {
    }

    if (irq_cause != CSR_MCAUSE_MEI ||
        irq_source_id != PLIC_SOURCE_MAILBOX ||
        irq_src != NODE0_ADDR ||
        hsm_boot_state() != HSM_BOOT_STATE_ONLINE ||
        hsm_boot_read_pong() != hsm_boot_make_pong(hsm_boot_read_ping())) {
        host_fail(0x30u);
        for (;;) {
        }
    }

    host_pass();
    for (;;) {
    }
}
