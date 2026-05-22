#ifndef PLATFORM_PLIC_H
#define PLATFORM_PLIC_H

#include "platform/types.h"

#define PLIC_BASE_ADDR         0x0000000060080000ULL
#define PLIC_REGION_SIZE       0x0000000000211000ULL
#define PLIC_SOURCE_MAILBOX    1u

#define PLIC_PRIORITY1_OFF     0x00000004ULL
#define PLIC_PENDING_OFF       0x00001000ULL
#define PLIC_ENABLE_M_OFF      0x00002000ULL
#define PLIC_ENABLE_S_OFF      0x00002080ULL
#define PLIC_THRESHOLD_M_OFF   0x00200000ULL
#define PLIC_CLAIM_M_OFF       0x00200004ULL
#define PLIC_THRESHOLD_S_OFF   0x00201000ULL
#define PLIC_CLAIM_S_OFF       0x00201004ULL

static inline volatile u32 *plic_reg_ptr(u64 offset) {
    return (volatile u32 *)(unsigned long)(PLIC_BASE_ADDR + offset);
}

static inline u32 plic_reg_read(u64 offset) {
    return *plic_reg_ptr(offset);
}

static inline void plic_reg_write(u64 offset, u32 value) {
    *plic_reg_ptr(offset) = value;
}

static inline u64 plic_priority_offset(u32 source_id) {
    return ((u64)source_id) << 2;
}

static inline void plic_set_priority(u32 source_id, u32 priority) {
    plic_reg_write(plic_priority_offset(source_id), priority & 0x7u);
}

static inline u32 plic_pending_word(void) {
    return plic_reg_read(PLIC_PENDING_OFF);
}

static inline void plic_set_enable_m(u32 value) {
    plic_reg_write(PLIC_ENABLE_M_OFF, value);
}

static inline void plic_set_enable_s(u32 value) {
    plic_reg_write(PLIC_ENABLE_S_OFF, value);
}

static inline u32 plic_enable_mask_for(u32 source_id) {
    return 1u << (source_id & 31u);
}

static inline void plic_enable_m_source(u32 source_id) {
    plic_set_enable_m(plic_reg_read(PLIC_ENABLE_M_OFF) | plic_enable_mask_for(source_id));
}

static inline void plic_enable_s_source(u32 source_id) {
    plic_set_enable_s(plic_reg_read(PLIC_ENABLE_S_OFF) | plic_enable_mask_for(source_id));
}

static inline void plic_disable_all_m(void) {
    plic_set_enable_m(0u);
}

static inline void plic_disable_all_s(void) {
    plic_set_enable_s(0u);
}

static inline void plic_set_threshold_m(u32 threshold) {
    plic_reg_write(PLIC_THRESHOLD_M_OFF, threshold & 0x7u);
}

static inline void plic_set_threshold_s(u32 threshold) {
    plic_reg_write(PLIC_THRESHOLD_S_OFF, threshold & 0x7u);
}

static inline u32 plic_claim_m(void) {
    return plic_reg_read(PLIC_CLAIM_M_OFF);
}

static inline u32 plic_claim_s(void) {
    return plic_reg_read(PLIC_CLAIM_S_OFF);
}

static inline void plic_complete_m(u32 source_id) {
    plic_reg_write(PLIC_CLAIM_M_OFF, source_id);
}

static inline void plic_complete_s(u32 source_id) {
    plic_reg_write(PLIC_CLAIM_S_OFF, source_id);
}

static inline void plic_init_mailbox_m(void) {
    plic_disable_all_s();
    plic_disable_all_m();
    plic_set_priority(PLIC_SOURCE_MAILBOX, 1u);
    plic_set_threshold_m(0u);
    plic_enable_m_source(PLIC_SOURCE_MAILBOX);
}

static inline void plic_init_mailbox_s(void) {
    plic_disable_all_m();
    plic_disable_all_s();
    plic_set_priority(PLIC_SOURCE_MAILBOX, 1u);
    plic_set_threshold_s(0u);
    plic_enable_s_source(PLIC_SOURCE_MAILBOX);
}

#endif
