#ifndef PLATFORM_HOST_H
#define PLATFORM_HOST_H

#include "platform/types.h"

#define HOST_STATUS_ADDR 0x0000000060020000ULL

static inline volatile u32 *host_status_reg(void) {
    return (volatile u32 *)(unsigned long)HOST_STATUS_ADDR;
}

static inline void host_set_status(u32 value) {
    *host_status_reg() = value;
}

static inline void host_pass(void) {
    host_set_status(1u);
}

static inline void host_fail(u32 value) {
    host_set_status(value);
}

#endif
