#include "platform/csr.h"
#include "platform/host.h"
#include "platform/trap.h"
#include "platform/types.h"

#define ILLEGAL_INST   0xffffffffull

static volatile u32 seen_ecall   = 0u;
static volatile u32 seen_ebreak  = 0u;
static volatile u32 seen_illegal = 0u;
static volatile u32 fail_code    = 0u;
static volatile u64 illegal_tval = 0ull;

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval) {
    (void)cause;
    (void)epc;
    (void)tval;
    host_fail(10u);
    for (;;) {
    }
}

void trap_exception_handler(u64 cause, u64 epc, u64 tval) {
    if (cause == CSR_MCAUSE_ECALL_M) {
        seen_ecall = 1u;
    } else if (cause == CSR_MCAUSE_BREAKPOINT) {
        seen_ebreak = 1u;
    } else if (cause == CSR_MCAUSE_ILLEGAL_INSN) {
        seen_illegal = 1u;
        illegal_tval = tval;
    } else {
        fail_code = 10u;
    }

    csr_write_mepc(epc + 4ull);
}

int main(void) {
    csr_write_mtvec((u64)(unsigned long)trap_entry);

    __asm__ volatile ("ecall" ::: "memory");
    __asm__ volatile ("ebreak" ::: "memory");
    __asm__ volatile (".4byte 0xffffffff" ::: "memory");

    if (seen_ecall == 0u)
        fail_code = 1u;
    else if (seen_ebreak == 0u)
        fail_code = 2u;
    else if (seen_illegal == 0u)
        fail_code = 3u;
    else if (illegal_tval != ILLEGAL_INST)
        fail_code = 4u;
    else
        fail_code = 0u;

    if (fail_code == 0u)
        host_pass();
    else
        host_fail(fail_code);

    for (;;) {
    }
}
