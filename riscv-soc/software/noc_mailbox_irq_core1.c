#include "platform/csr.h"
#include "platform/host.h"
#include "platform/mailbox.h"
#include "platform/plic.h"
#include "platform/trap.h"
#include "platform/types.h"

#define NODE0_ADDR 0x00u
#define MSG_REQ    0x12345678u
#define MSG_ACK    0xA5A5A5A5u

static volatile u32 irq_seen = 0u;
static volatile u32 irq_msg = 0u;
static volatile u32 irq_src = 0u;
static volatile u32 irq_source_id = 0u;
static volatile u64 irq_cause = 0u;

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval) {
    mailbox_packet_t packet;

    (void)epc;
    (void)tval;

    irq_cause = cause;
    if (cause != CSR_MCAUSE_MEI) {
        host_fail(0xE2u);
        for (;;) {
        }
    }

    irq_source_id = plic_claim_m();
    if (irq_source_id != PLIC_SOURCE_MAILBOX) {
        host_fail(0xE2u);
        for (;;) {
        }
    }

    packet = mailbox_recv_packet();
    plic_complete_m(irq_source_id);

    irq_src = packet.src;
    irq_msg = packet.data;
    if (irq_msg == MSG_REQ) {
        mailbox_send_word(MSG_ACK);
    }
    irq_seen = 1u;
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    host_fail(0xE3u);
    for (;;) {
    }
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);
    mailbox_init(NODE0_ADDR, 1);
    plic_init_mailbox_m();
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);

    while (irq_seen == 0u) {
    }

    if (irq_cause == CSR_MCAUSE_MEI &&
        irq_source_id == PLIC_SOURCE_MAILBOX &&
        irq_src == NODE0_ADDR &&
        irq_msg == MSG_REQ) {
        host_pass();
    } else {
        host_fail(3u);
    }

    for (;;) {
    }
}
