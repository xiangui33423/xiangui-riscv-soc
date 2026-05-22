#ifndef PLATFORM_TRAP_CAUSE_H
#define PLATFORM_TRAP_CAUSE_H

#include "platform/types.h"

#define CSR_MCAUSE_INTERRUPT_BIT (1ull << 63)
#define CSR_MCAUSE_SSI          (CSR_MCAUSE_INTERRUPT_BIT | 1ull)
#define CSR_MCAUSE_ILLEGAL_INSN 2ull
#define CSR_MCAUSE_BREAKPOINT   3ull
#define CSR_MCAUSE_MSI          (CSR_MCAUSE_INTERRUPT_BIT | 3ull)
#define CSR_MCAUSE_STI          (CSR_MCAUSE_INTERRUPT_BIT | 5ull)
#define CSR_MCAUSE_MTI          (CSR_MCAUSE_INTERRUPT_BIT | 7ull)
#define CSR_MCAUSE_SEI          (CSR_MCAUSE_INTERRUPT_BIT | 9ull)
#define CSR_MCAUSE_ECALL_M      11ull
#define CSR_MCAUSE_MEI          (CSR_MCAUSE_INTERRUPT_BIT | 11ull)

#endif
