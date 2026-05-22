#include "platform/csr.h"
#include "platform/host.h"
#include "platform/mailbox.h"
#include "platform/plic.h"
#include "platform/trap.h"
#include "platform/types.h"

#define NODE0_ADDR 0x00u

#define ROUNDS      4u
#define SELF_TAG    0x80u
#define PEER_TAG    0x40u
#define SELF_SEED   0x2468ACE0u
#define PEER_SEED   0x13579BDFu

static volatile u32 irq_count = 0u;
static volatile u32 irq_msg   = 0u;
static volatile u32 irq_src   = 0u;
static volatile u32 irq_source_id = 0u;
static volatile u64 irq_cause = 0u;

static inline u32 rol32(u32 value, u32 shamt) {
    return (value << shamt) | (value >> (32u - shamt));
}

static u32 compute_token(u32 seed, u32 round, u32 tag) {
    u32 x = seed ^ ((round + 1u) << 16) ^ (tag << 24);

    for (u32 i = 0; i < 64u; ++i) {
        x ^= rol32(x + 0x31u + tag + i, 5u);
        x += ((round + 1u) << 3) + i + 0x55u;
        x ^= x >> 7;
        x = rol32(x, 3u);
    }

    return (tag << 24) | ((round & 0xffu) << 16) | (x & 0xffffu);
}

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval) {
    mailbox_packet_t packet;

    (void)epc;
    (void)tval;

    irq_cause = cause;
    if (cause != CSR_MCAUSE_MEI) {
        host_fail(0xE6u);
        for (;;) {
        }
    }

    irq_source_id = plic_claim_m();
    if (irq_source_id != PLIC_SOURCE_MAILBOX) {
        host_fail(0xE6u);
        for (;;) {
        }
    }

    packet = mailbox_recv_packet();
    plic_complete_m(irq_source_id);

    irq_src = packet.src;
    irq_msg = packet.data;
    irq_count++;
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    host_fail(0xE7u);
    for (;;) {
    }
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);
    mailbox_init(NODE0_ADDR, 1);
    plic_init_mailbox_m();
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);

    for (u32 round = 0; round < ROUNDS; ++round) {
        u32 seen = irq_count;
        u32 expected = compute_token(PEER_SEED, round, PEER_TAG);

        mailbox_send_blocking(compute_token(SELF_SEED, round, SELF_TAG));

        while (irq_count == seen) {
        }

        if (irq_cause != CSR_MCAUSE_MEI) {
            host_fail(0x80u + round);
            for (;;) {
            }
        }

        if (irq_source_id != PLIC_SOURCE_MAILBOX ||
            irq_src != NODE0_ADDR ||
            irq_msg != expected) {
            host_fail(0xA0u + round);
            for (;;) {
            }
        }
    }

    if (irq_count != ROUNDS) {
        host_fail(0xC0u);
    } else {
        host_pass();
    }

    for (;;) {
    }
}
