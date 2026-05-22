// Minimal UART test - single write, no infinite loop

#define UART_BASE 0x60000000
#define UART_TX_FIFO 0x04

void hit_good_trap(void) {
    // Empty function, will just return
}

int main(void) {
    // Write 'P' to UART
    volatile unsigned int *uart_tx = (volatile unsigned int *)(UART_BASE + UART_TX_FIFO);
    *uart_tx = 'P';
    *uart_tx = 'A';
    *uart_tx = 'S';
    *uart_tx = 'S';
    *uart_tx = '\n';

    return 0;
}
