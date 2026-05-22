// Simple test: 1+1==2
// If pass, write 'P' to UART
// If fail, write 'F' to UART

#define UART_BASE 0x60000000
#define UART_TX_FIFO 0x04

void write_char(char c) {
    volatile unsigned int *uart_tx = (volatile unsigned int *)(UART_BASE + UART_TX_FIFO);
    *uart_tx = c;
}

void hit_good_trap(void) {
    while(1);  // Hang here
}

int main(void) {
    int a = 1;
    int b = 1;
    int result = a + b;

    if (result == 2) {
        write_char('P');  // Pass
        write_char('A');
        write_char('S');
        write_char('S');
        write_char('\n');
    } else {
        write_char('F');  // Fail
        write_char('A');
        write_char('I');
        write_char('L');
        write_char('\n');
    }

    // Loop forever
    while(1);

    return 0;
}
