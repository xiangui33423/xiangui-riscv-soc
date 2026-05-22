#include "platform/host.h"
#include "platform/mailbox.h"
#include "platform/types.h"
#include "platform/uart.h"

#define NODE0_ADDR 0x00u
#define NODE5_ADDR 0x11u

int main(void) {
    mailbox_packet_t msg;

    mailbox_init(NODE0_ADDR, 0);
    uart_puts("core1:wait\n");

    msg = mailbox_recv_packet_blocking();
    if (msg.src == NODE0_ADDR && msg.data == 0x12345678u) {
        uart_puts("core1:ack\n");
        mailbox_send_word(0xA5A5A5A5u);
        host_pass();
    } else {
        uart_puts("core1:fail\n");
        host_fail(3u);
    }

    for (;;) {
    }
}
