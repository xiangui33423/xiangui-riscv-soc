#ifndef PLATFORM_SHARED_SCRATCHPAD_H
#define PLATFORM_SHARED_SCRATCHPAD_H

#include "platform/types.h"

#define SHARED_SCRATCH_BASE_ADDR 0x0000000060030000ULL
#define SHARED_SCRATCH_SIZE      0x0000000000000100ULL

static inline volatile u32 *shared_word_reg(u32 index) {
    return (volatile u32 *)(unsigned long)(SHARED_SCRATCH_BASE_ADDR + ((u64)index << 2));
}

static inline void shared_write_word(u32 index, u32 value) {
    *shared_word_reg(index) = value;
}

static inline u32 shared_read_word(u32 index) {
    return *shared_word_reg(index);
}

#endif
