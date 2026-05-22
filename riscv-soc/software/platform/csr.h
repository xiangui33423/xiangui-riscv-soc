#ifndef PLATFORM_CSR_H
#define PLATFORM_CSR_H

#include "platform/trap_cause.h"

#define CSR_MSTATUS_MIE  (1ull << 3)
#define CSR_MIE_SEIE     (1ull << 9)
#define CSR_MIE_MEIE     (1ull << 11)

static inline void csr_write_mtvec(u64 value) {
    __asm__ volatile ("csrw mtvec, %0" :: "r"(value));
}

static inline void csr_write_mepc(u64 value) {
    __asm__ volatile ("csrw mepc, %0" :: "r"(value));
}

static inline void csr_set_mie(u64 value) {
    __asm__ volatile ("csrs mie, %0" :: "r"(value));
}

static inline void csr_set_mstatus(u64 value) {
    __asm__ volatile ("csrs mstatus, %0" :: "r"(value));
}

static inline u64 csr_read_mepc(void) {
    u64 value;
    __asm__ volatile ("csrr %0, mepc" : "=r"(value));
    return value;
}

static inline u64 csr_read_mcause(void) {
    u64 value;
    __asm__ volatile ("csrr %0, mcause" : "=r"(value));
    return value;
}

static inline u64 csr_read_mtval(void) {
    u64 value;
    __asm__ volatile ("csrr %0, mtval" : "=r"(value));
    return value;
}

static inline u64 csr_read_mhartid(void) {
    u64 value;
    __asm__ volatile ("csrr %0, mhartid" : "=r"(value));
    return value;
}

static inline int csr_cause_is_interrupt(u64 cause) {
    return (cause & CSR_MCAUSE_INTERRUPT_BIT) != 0ull;
}

static inline u64 csr_cause_code(u64 cause) {
    return cause & ~CSR_MCAUSE_INTERRUPT_BIT;
}

static inline void cpu_fence_rw_rw(void) {
    __asm__ volatile ("fence rw, rw" ::: "memory");
}

#endif
