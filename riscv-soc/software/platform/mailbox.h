#ifndef PLATFORM_MAILBOX_H
#define PLATFORM_MAILBOX_H

#include "platform/mailbox_regs.h"
#include "platform/trap_cause.h"
#include "platform/types.h"

typedef struct {
    u32 raw;
} mailbox_status_t;

typedef struct {
    u32 data;
    u32 src;
} mailbox_packet_t;

static inline u32 mailbox_ctrl(void) {
    return mailbox_reg_read(MAILBOX_REG_CTRL);
}

static inline void mailbox_set_dest(u32 dest) {
    mailbox_reg_write(MAILBOX_REG_DEST, dest);
}

static inline u32 mailbox_status(void) {
    return mailbox_reg_read(MAILBOX_REG_STATUS);
}

static inline mailbox_status_t mailbox_read_status(void) {
    mailbox_status_t status;
    status.raw = mailbox_status();
    return status;
}

static inline int mailbox_status_rx_valid_raw(u32 status) {
    return (status & MAILBOX_STATUS_RX_VALID) != 0u;
}

static inline int mailbox_status_tx_ready_raw(u32 status) {
    return (status & MAILBOX_STATUS_TX_READY) != 0u;
}

static inline int mailbox_status_overflow_raw(u32 status) {
    return (status & MAILBOX_STATUS_RX_OVERFLOW) != 0u;
}

static inline int mailbox_status_irq_raw(u32 status) {
    return (status & MAILBOX_STATUS_IRQ) != 0u;
}

static inline int mailbox_status_has_rx(mailbox_status_t status) {
    return mailbox_status_rx_valid_raw(status.raw);
}

static inline int mailbox_status_can_tx(mailbox_status_t status) {
    return mailbox_status_tx_ready_raw(status.raw);
}

static inline int mailbox_status_has_overflow(mailbox_status_t status) {
    return mailbox_status_overflow_raw(status.raw);
}

static inline int mailbox_status_has_irq(mailbox_status_t status) {
    return mailbox_status_irq_raw(status.raw);
}

static inline int mailbox_tx_ready(void) {
    return mailbox_status_tx_ready_raw(mailbox_status());
}

static inline int mailbox_rx_valid(void) {
    return mailbox_status_rx_valid_raw(mailbox_status());
}

static inline int mailbox_rx_overflow(void) {
    return mailbox_status_overflow_raw(mailbox_status());
}

static inline int mailbox_irq_pending(void) {
    return mailbox_status_irq_raw(mailbox_status());
}

static inline int mailbox_irq_enabled(void) {
    return (mailbox_ctrl() & MAILBOX_CTRL_IRQ_ENABLE) != 0u;
}

static inline void mailbox_send_word(u32 value) {
    mailbox_reg_write(MAILBOX_REG_TX, value);
}

static inline int mailbox_try_send_word(u32 value) {
    if (!mailbox_tx_ready())
        return 0;
    mailbox_send_word(value);
    return 1;
}

static inline void mailbox_send_blocking(u32 value) {
    while (!mailbox_tx_ready()) {
    }
    mailbox_send_word(value);
}

static inline u32 mailbox_recv_word(void) {
    return mailbox_reg_read(MAILBOX_REG_RX_DATA);
}

static inline u32 mailbox_recv_src(void) {
    return mailbox_reg_read(MAILBOX_REG_RX_SRC);
}

static inline mailbox_packet_t mailbox_recv_packet(void) {
    mailbox_packet_t packet;
    packet.src = mailbox_recv_src();
    packet.data = mailbox_recv_word();
    return packet;
}

static inline int mailbox_try_recv_packet(mailbox_packet_t *packet) {
    if (!mailbox_rx_valid())
        return 0;
    *packet = mailbox_recv_packet();
    return 1;
}

static inline mailbox_packet_t mailbox_recv_packet_blocking(void) {
    while (!mailbox_rx_valid()) {
    }
    return mailbox_recv_packet();
}

static inline void mailbox_set_irq_enabled(int enable) {
    mailbox_reg_write(MAILBOX_REG_CTRL, enable ? MAILBOX_CTRL_IRQ_ENABLE : 0u);
}

static inline void mailbox_enable_irq(void) {
    mailbox_set_irq_enabled(1);
}

static inline void mailbox_disable_irq(void) {
    mailbox_set_irq_enabled(0);
}

static inline void mailbox_clear_overflow(void) {
    mailbox_reg_write(MAILBOX_REG_CTRL,
        (mailbox_irq_enabled() ? MAILBOX_CTRL_IRQ_ENABLE : 0u) |
        MAILBOX_CTRL_CLEAR_OVERFLOW);
}

static inline void mailbox_init(u32 dest, int enable_irq) {
    mailbox_set_dest(dest);
    mailbox_set_irq_enabled(enable_irq);
}

static inline int mailbox_claim_irq(u64 cause, mailbox_packet_t *packet) {
    if (cause != CSR_MCAUSE_MEI && cause != CSR_MCAUSE_SEI)
        return 0;
    if (packet)
        *packet = mailbox_recv_packet();
    else
        (void)mailbox_recv_word();
    return 1;
}

#endif
