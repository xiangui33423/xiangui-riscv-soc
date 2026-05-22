#include "trap.h"

#define UART_BASE 0x60000000
#define UART_TX_FIFO (UART_BASE + 0x04)

// 在.rodata段创建常量数据（避免store-load依赖）
const char test_data[4] = {'A', 'B', 'C', '\n'};

int main(void)
{
    volatile unsigned int *uart_tx = (volatile unsigned int *)UART_TX_FIFO;

    // 强制产生 load-use hazard：
    // 1. lbu 从.rodata内存加载
    // 2. 立即在下一条指令使用
    volatile char ch1 = test_data[0];  // Load 'A'
    *uart_tx = ch1;  // 立即使用 -> load-use hazard

    volatile char ch2 = test_data[1];  // Load 'B'
    *uart_tx = ch2;  // 立即使用 -> load-use hazard

    volatile char ch3 = test_data[2];  // Load 'C'
    *uart_tx = ch3;  // 立即使用 -> load-use hazard

    *uart_tx = test_data[3];  // Load '\n' 并立即使用

    hit_good_trap();
    return 0;
}
