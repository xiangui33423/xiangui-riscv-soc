#include "printf.h"
#include "trap.h"

#define UART_BASE 0x60000000
#define UART_TX_FIFO 0x04

int main() {
    volatile unsigned int *uart = (volatile unsigned int *)UART_BASE;

    // Test 1: Direct UART write
    uart[UART_TX_FIFO/4] = 'H';
    uart[UART_TX_FIFO/4] = 'i';
    uart[UART_TX_FIFO/4] = '!';
    uart[UART_TX_FIFO/4] = '\n';

    // Test 2: Using printf - COMMENTED OUT FOR NOW
    // printf("Hello from RISC-V!\n");

    return 0;
}
