#ifndef PLATFORM_MAILBOX_REGS_H
#define PLATFORM_MAILBOX_REGS_H

#include "platform/types.h"

#define MAILBOX_BASE_ADDR      0x0000000060010000ULL
#define MAILBOX_REGION_SIZE    0x0000000000000100ULL
#define MAILBOX_REG_TX         0x00ULL
#define MAILBOX_REG_DEST       0x04ULL
#define MAILBOX_REG_STATUS     0x08ULL
#define MAILBOX_REG_RX_DATA    0x0CULL
#define MAILBOX_REG_RX_SRC     0x10ULL
#define MAILBOX_REG_CTRL       0x14ULL

#define MAILBOX_CTRL_IRQ_ENABLE     (1u << 0)
#define MAILBOX_CTRL_CLEAR_OVERFLOW (1u << 1)

#define MAILBOX_STATUS_RX_VALID    (1u << 0)
#define MAILBOX_STATUS_TX_READY    (1u << 1)
#define MAILBOX_STATUS_RX_OVERFLOW (1u << 2)
#define MAILBOX_STATUS_IRQ         (1u << 3)

static inline volatile u32 *mailbox_reg_ptr(u64 offset) {
    return (volatile u32 *)(unsigned long)(MAILBOX_BASE_ADDR + offset);
}

static inline u32 mailbox_reg_read(u64 offset) {
    return *mailbox_reg_ptr(offset);
}

static inline void mailbox_reg_write(u64 offset, u32 value) {
    *mailbox_reg_ptr(offset) = value;
}

#endif
