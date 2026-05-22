// Ultra-simple UART test - write one character only

#define UART_BASE 0x60000000
#define UART_TX_FIFO 0x04

void hit_good_trap(void) {
    while(1);
}

int main(void) {
    // Write 'P' to UART
    volatile unsigned int *uart_tx = (volatile unsigned int *)(UART_BASE + UART_TX_FIFO);
    *uart_tx = 'P';

    // Infinite loop
    while(1);

    return 0;
}
