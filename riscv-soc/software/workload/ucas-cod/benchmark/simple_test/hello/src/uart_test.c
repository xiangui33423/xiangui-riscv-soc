// Simple UART test - write directly to UART without printf

#include "trap.h"

#define UART_TX_FIFO		0x04
extern volatile unsigned int *uart;

void write_char(char c) {
    uart[UART_TX_FIFO/4] = c;
}

int main(void) {
    write_char('H');
    write_char('e');
    write_char('l');
    write_char('l');
    write_char('o');
    write_char('!');
    write_char('\n');

    // Loop forever
    while(1);

    return 0;
}
