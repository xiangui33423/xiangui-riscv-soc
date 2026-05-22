#ifndef PLATFORM_TRAP_H
#define PLATFORM_TRAP_H

#include "platform/types.h"

extern void trap_entry(void);

void trap_interrupt_handler(u64 cause, u64 epc, u64 tval);
void trap_exception_handler(u64 cause, u64 epc, u64 tval);

#endif
