#include "trap.h"

#define UART_BASE 0x60000000
#define UART_TX_FIFO (UART_BASE + 0x04)

int main(void)
{
	// 直接写UART寄存器，不使用printf
	volatile unsigned int *uart_tx = (volatile unsigned int *)UART_TX_FIFO;

	// 输出简单字符串 "OK\n"
	*uart_tx = 'O';
	*uart_tx = 'K';
	*uart_tx = '\n';

	return 0;
}
