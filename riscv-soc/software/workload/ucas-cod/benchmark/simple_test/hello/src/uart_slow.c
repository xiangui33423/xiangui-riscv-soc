// UART test with delays between writes to allow AXI transactions to complete

#define UART_BASE 0x60000000
#define UART_TX_FIFO 0x04

// Simple delay loop
void delay() {
    for (volatile int i = 0; i < 100; i++);
}

int main(void) {
    volatile unsigned int *uart_tx = (volatile unsigned int *)(UART_BASE + UART_TX_FIFO);
    
    *uart_tx = 'P';
    delay();
    
    *uart_tx = 'A';
    delay();
    
    *uart_tx = 'S';
    delay();
    
    *uart_tx = 'S';
    delay();
    
    *uart_tx = '\n';
    delay();

    return 0;
}

void hit_good_trap(void) {
    while(1);  // Infinite loop to stop execution
}
