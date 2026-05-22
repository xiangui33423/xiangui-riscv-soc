#include "platform/csr.h"
#include "platform/host.h"
#include "platform/hsm_boot.h"
#include "platform/mailbox_ipi.h"
#include "platform/plic.h"
#include "platform/sbi_hsm.h"
#include "platform/trap.h"
#include "platform/types.h"

static volatile u32 irq_source_id = 0u;
static volatile u32 irq_src = 0u;
static volatile ipi_message_t irq_msg;
static volatile u32 online = 0u;

static void secondary_fail(u32 code) {
    hsm_boot_write_error(code);
    host_fail(code);
    for (;;) {
    }
}

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval) {
    mailbox_ipi_packet_t packet;
    u64 start_addr;
    u64 opaque;
    u32 source_id = 0u;

    (void)epc;
    (void)tval;

    if (!mailbox_ipi_claim_plic_m(cause, &packet, &source_id))
        secondary_fail(0x31u);

    irq_source_id = source_id;
    irq_src = packet.packet.src;
    irq_msg = packet.msg;
    hsm_boot_record_message(packet.packet.data);

    if (irq_src != NOC_HSM_PRIMARY_NODE_ADDR ||
        !ipi_message_matches(packet.msg, IPI_TYPE_HSM_START, NOC_HSM_START_SEQ, NOC_HSM_START_TOKEN))
        secondary_fail(0x32u);

    if (hsm_boot_state() != HSM_BOOT_STATE_START_PENDING)
        secondary_fail(0x33u);

    start_addr = hsm_boot_read_start_addr();
    opaque = hsm_boot_read_opaque();
    hsm_boot_write_observed_start_addr(start_addr);
    hsm_boot_write_observed_opaque(opaque);

    if (hsm_boot_read_target_hart() != (u32)NOC_HSM_SECONDARY_HARTID ||
        start_addr != NOC_HSM_START_ADDR_TOKEN ||
        opaque != NOC_HSM_OPAQUE_TOKEN)
        secondary_fail(0x34u);

    hsm_boot_publish_state(HSM_BOOT_STATE_STARTED);
    hsm_boot_publish_state(HSM_BOOT_STATE_ONLINE);
    online = 1u;
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    secondary_fail(0x35u);
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);
    mailbox_ipi_init(NOC_HSM_PRIMARY_NODE_ADDR, 1);
    plic_init_mailbox_m();
    hsm_boot_publish_state(HSM_BOOT_STATE_PARKED);
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);

    while (online == 0u) {
    }

    if (irq_source_id != PLIC_SOURCE_MAILBOX ||
        irq_src != NOC_HSM_PRIMARY_NODE_ADDR ||
        !ipi_message_matches(irq_msg, IPI_TYPE_HSM_START, NOC_HSM_START_SEQ, NOC_HSM_START_TOKEN) ||
        hsm_boot_state() != HSM_BOOT_STATE_ONLINE)
        secondary_fail(0x36u);

    host_pass();
    for (;;) {
    }
}
