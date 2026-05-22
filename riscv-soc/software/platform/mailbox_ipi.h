#ifndef PLATFORM_MAILBOX_IPI_H
#define PLATFORM_MAILBOX_IPI_H

#include "platform/ipi.h"
#include "platform/mailbox.h"
#include "platform/plic.h"
#include "platform/types.h"

typedef struct {
    mailbox_packet_t packet;
    ipi_message_t    msg;
} mailbox_ipi_packet_t;

static inline mailbox_ipi_packet_t mailbox_ipi_from_packet(mailbox_packet_t packet) {
    mailbox_ipi_packet_t ipi_packet;
    ipi_packet.packet = packet;
    ipi_packet.msg = ipi_decode_message(packet.data);
    return ipi_packet;
}

static inline void mailbox_ipi_init(u32 dest, int enable_irq) {
    mailbox_init(dest, enable_irq);
}

static inline void mailbox_ipi_send(u32 type, u32 seq, u32 value) {
    mailbox_send_word(ipi_encode(type, seq, value));
}

static inline int mailbox_ipi_try_send(u32 type, u32 seq, u32 value) {
    return mailbox_try_send_word(ipi_encode(type, seq, value));
}

static inline int mailbox_ipi_try_send_message(ipi_message_t msg) {
    return mailbox_try_send_word(ipi_encode_message(msg));
}

static inline void mailbox_ipi_send_message(ipi_message_t msg) {
    mailbox_send_word(ipi_encode_message(msg));
}

static inline void mailbox_ipi_send_message_blocking(ipi_message_t msg) {
    mailbox_send_blocking(ipi_encode_message(msg));
}

static inline void mailbox_ipi_send_blocking(u32 type, u32 seq, u32 value) {
    mailbox_send_blocking(ipi_encode(type, seq, value));
}

static inline int mailbox_ipi_try_recv(mailbox_ipi_packet_t *packet) {
    mailbox_packet_t raw_packet;
    if (!mailbox_try_recv_packet(&raw_packet))
        return 0;
    *packet = mailbox_ipi_from_packet(raw_packet);
    return 1;
}

static inline mailbox_ipi_packet_t mailbox_ipi_recv_blocking(void) {
    return mailbox_ipi_from_packet(mailbox_recv_packet_blocking());
}

static inline int mailbox_ipi_claim(u64 cause, mailbox_ipi_packet_t *packet) {
    mailbox_packet_t raw_packet;
    if (!mailbox_claim_irq(cause, &raw_packet))
        return 0;
    if (packet)
        *packet = mailbox_ipi_from_packet(raw_packet);
    return 1;
}

static inline int mailbox_ipi_claim_plic_m(u64 cause, mailbox_ipi_packet_t *packet, u32 *source_id) {
    mailbox_packet_t raw_packet;
    u32 claimed;

    if (cause != CSR_MCAUSE_MEI)
        return 0;

    claimed = plic_claim_m();
    if (claimed != PLIC_SOURCE_MAILBOX)
        return 0;

    raw_packet = mailbox_recv_packet();
    plic_complete_m(claimed);

    if (source_id)
        *source_id = claimed;
    if (packet)
        *packet = mailbox_ipi_from_packet(raw_packet);
    return 1;
}

static inline int mailbox_ipi_claim_plic_s(u64 cause, mailbox_ipi_packet_t *packet, u32 *source_id) {
    mailbox_packet_t raw_packet;
    u32 claimed;

    if (cause != CSR_MCAUSE_SEI)
        return 0;

    claimed = plic_claim_s();
    if (claimed != PLIC_SOURCE_MAILBOX)
        return 0;

    raw_packet = mailbox_recv_packet();
    plic_complete_s(claimed);

    if (source_id)
        *source_id = claimed;
    if (packet)
        *packet = mailbox_ipi_from_packet(raw_packet);
    return 1;
}

#endif
