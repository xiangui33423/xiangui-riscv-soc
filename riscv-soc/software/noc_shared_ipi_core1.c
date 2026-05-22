#include "platform/csr.h"
#include "platform/host.h"
#include "platform/ipi.h"
#include "platform/mailbox_ipi.h"
#include "platform/plic.h"
#include "platform/shared_scratchpad.h"
#include "platform/trap.h"
#include "platform/types.h"

#define NODE0_ADDR  0x00u
#define ROUNDS      4u
#define WORDS       4u

static volatile u32 irq_count = 0u;
static volatile u32 irq_msg   = 0u;
static volatile u32 irq_src   = 0u;
static volatile u32 irq_source_id = 0u;
static volatile u64 irq_cause = 0u;

static u32 make_input(u32 round, u32 lane) {
    return 0x10000000u ^ ((round + 1u) << 20) ^ (lane * 0x01010101u) ^ (round * 0x00012345u);
}

static u32 make_output(u32 input, u32 round, u32 lane) {
    return (input ^ (0x55AA0000u | (round << 8) | lane)) + 0x1020304u + round + lane;
}

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval) {
    mailbox_ipi_packet_t packet;
    mailbox_packet_t raw_packet;

    (void)epc;
    (void)tval;

    irq_cause = cause;
    if (cause != CSR_MCAUSE_MEI) {
        host_fail(0xEAu);
        for (;;) {
        }
    }

    irq_source_id = plic_claim_m();
    if (irq_source_id != PLIC_SOURCE_MAILBOX) {
        host_fail(0xEAu);
        for (;;) {
        }
    }

    raw_packet = mailbox_recv_packet();
    plic_complete_m(irq_source_id);
    packet = mailbox_ipi_from_packet(raw_packet);

    irq_src = packet.packet.src;
    irq_msg = packet.packet.data;
    irq_count++;
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    host_fail(0xEBu);
    for (;;) {
    }
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);
    mailbox_ipi_init(NODE0_ADDR, 1);
    plic_init_mailbox_m();
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);

    for (u32 round = 0; round < ROUNDS; ++round) {
        u32 seen = irq_count;

        while (irq_count == seen) {
        }

        if (irq_cause != CSR_MCAUSE_MEI) {
            host_fail(0x80u + round);
            for (;;) {
            }
        }

        ipi_message_t irq = ipi_decode_message(irq_msg);
        if (irq_source_id != PLIC_SOURCE_MAILBOX ||
            irq_src != NODE0_ADDR ||
            !ipi_message_matches(irq, IPI_TYPE_SHMEM_READY, round, WORDS)) {
            host_fail(0xA0u + round);
            for (;;) {
            }
        }

        cpu_fence_rw_rw();
        for (u32 lane = 0; lane < WORDS; ++lane) {
            u32 input = shared_read_word(lane);
            if (input != make_input(round, lane)) {
                host_fail(0xC0u + round);
                for (;;) {
                }
            }
            shared_write_word(WORDS + lane, make_output(input, round, lane));
        }

        cpu_fence_rw_rw();
        mailbox_ipi_send_message_blocking(ipi_make(IPI_TYPE_SHMEM_DONE, round, WORDS));
    }

    host_pass();
    for (;;) {
    }
}
