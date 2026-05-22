#include "platform/host.h"
#include "platform/mailbox.h"
#include "platform/types.h"
#include "platform/uart.h"

#define NODE0_ADDR 0x00u
#define NODE5_ADDR 0x11u

int main(void) {
    mailbox_packet_t ack;

    mailbox_init(NODE5_ADDR, 0);
    uart_puts("core0:send\n");
    mailbox_send_word(0x12345678u);

    ack = mailbox_recv_packet_blocking();
    if (ack.src == NODE5_ADDR && ack.data == 0xA5A5A5A5u) {
        uart_puts("core0:pass\n");
        host_pass();
    } else {
        uart_puts("core0:fail\n");
        host_fail(2u);
    }

    for (;;) {
    }
}
