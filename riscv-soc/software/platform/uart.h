#ifndef PLATFORM_UART_H
#define PLATFORM_UART_H

#include "platform/types.h"

#define UART_BASE_ADDR 0x0000000060000000ULL

static inline volatile u32 *uart_tx_reg(void) {
    return (volatile u32 *)(unsigned long)UART_BASE_ADDR;
}

static inline void uart_putc(char c) {
    *uart_tx_reg() = (u32)c;
}

static inline void uart_puts(const char *s) {
    while (*s) {
        uart_putc(*s++);
    }
}

#endif
