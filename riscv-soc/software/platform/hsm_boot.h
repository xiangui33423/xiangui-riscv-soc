#ifndef PLATFORM_HSM_BOOT_H
#define PLATFORM_HSM_BOOT_H

#include "platform/csr.h"
#include "platform/ipi.h"
#include "platform/shared_scratchpad.h"
#include "platform/types.h"

enum {
    HSM_BOOT_STATE_RESET   = 0u,
    HSM_BOOT_STATE_PARKED  = 1u,
    HSM_BOOT_STATE_STARTED = 2u,
    HSM_BOOT_STATE_ONLINE  = 3u,
    HSM_BOOT_STATE_START_PENDING = 4u
};

enum {
    HSM_BOOT_SLOT_STATE    = 0u,
    HSM_BOOT_SLOT_LAST_MSG = 1u,
    HSM_BOOT_SLOT_PING     = 2u,
    HSM_BOOT_SLOT_PONG     = 3u,
    HSM_BOOT_SLOT_ERROR    = 4u,
    HSM_BOOT_SLOT_START_ADDR_LO = 5u,
    HSM_BOOT_SLOT_START_ADDR_HI = 6u,
    HSM_BOOT_SLOT_OPAQUE_LO     = 7u,
    HSM_BOOT_SLOT_OPAQUE_HI     = 8u,
    HSM_BOOT_SLOT_OBS_START_ADDR_LO = 9u,
    HSM_BOOT_SLOT_OBS_START_ADDR_HI = 10u,
    HSM_BOOT_SLOT_OBS_OPAQUE_LO     = 11u,
    HSM_BOOT_SLOT_OBS_OPAQUE_HI     = 12u,
    HSM_BOOT_SLOT_TARGET_HART       = 13u
};

static inline void hsm_boot_write_slot(u32 slot, u32 value) {
    shared_write_word(slot, value);
    cpu_fence_rw_rw();
}

static inline void hsm_boot_write_slot64(u32 slot_lo, u64 value) {
    shared_write_word(slot_lo, (u32)(value & 0xffffffffu));
    shared_write_word(slot_lo + 1u, (u32)(value >> 32));
    cpu_fence_rw_rw();
}

static inline u32 hsm_boot_read_slot(u32 slot) {
    cpu_fence_rw_rw();
    return shared_read_word(slot);
}

static inline u64 hsm_boot_read_slot64(u32 slot_lo) {
    u64 lo;
    u64 hi;
    cpu_fence_rw_rw();
    lo = (u64)shared_read_word(slot_lo);
    hi = (u64)shared_read_word(slot_lo + 1u);
    return lo | (hi << 32);
}

static inline void hsm_boot_publish_state(u32 state) {
    hsm_boot_write_slot(HSM_BOOT_SLOT_STATE, state);
}

static inline u32 hsm_boot_state(void) {
    return hsm_boot_read_slot(HSM_BOOT_SLOT_STATE);
}

static inline void hsm_boot_record_message(u32 raw_msg) {
    hsm_boot_write_slot(HSM_BOOT_SLOT_LAST_MSG, raw_msg);
}

static inline void hsm_boot_write_ping(u32 value) {
    hsm_boot_write_slot(HSM_BOOT_SLOT_PING, value);
}

static inline u32 hsm_boot_read_ping(void) {
    return hsm_boot_read_slot(HSM_BOOT_SLOT_PING);
}

static inline void hsm_boot_write_pong(u32 value) {
    hsm_boot_write_slot(HSM_BOOT_SLOT_PONG, value);
}

static inline u32 hsm_boot_read_pong(void) {
    return hsm_boot_read_slot(HSM_BOOT_SLOT_PONG);
}

static inline void hsm_boot_write_error(u32 value) {
    hsm_boot_write_slot(HSM_BOOT_SLOT_ERROR, value);
}

static inline void hsm_boot_write_start_addr(u64 value) {
    hsm_boot_write_slot64(HSM_BOOT_SLOT_START_ADDR_LO, value);
}

static inline u64 hsm_boot_read_start_addr(void) {
    return hsm_boot_read_slot64(HSM_BOOT_SLOT_START_ADDR_LO);
}

static inline void hsm_boot_write_opaque(u64 value) {
    hsm_boot_write_slot64(HSM_BOOT_SLOT_OPAQUE_LO, value);
}

static inline u64 hsm_boot_read_opaque(void) {
    return hsm_boot_read_slot64(HSM_BOOT_SLOT_OPAQUE_LO);
}

static inline void hsm_boot_write_observed_start_addr(u64 value) {
    hsm_boot_write_slot64(HSM_BOOT_SLOT_OBS_START_ADDR_LO, value);
}

static inline u64 hsm_boot_read_observed_start_addr(void) {
    return hsm_boot_read_slot64(HSM_BOOT_SLOT_OBS_START_ADDR_LO);
}

static inline void hsm_boot_write_observed_opaque(u64 value) {
    hsm_boot_write_slot64(HSM_BOOT_SLOT_OBS_OPAQUE_LO, value);
}

static inline u64 hsm_boot_read_observed_opaque(void) {
    return hsm_boot_read_slot64(HSM_BOOT_SLOT_OBS_OPAQUE_LO);
}

static inline void hsm_boot_write_target_hart(u32 hartid) {
    hsm_boot_write_slot(HSM_BOOT_SLOT_TARGET_HART, hartid);
}

static inline u32 hsm_boot_read_target_hart(void) {
    return hsm_boot_read_slot(HSM_BOOT_SLOT_TARGET_HART);
}

static inline u32 hsm_boot_make_pong(u32 ping) {
    return (ping ^ 0x5A5A1234u) + 0x01020304u;
}

static inline ipi_message_t hsm_boot_start_msg(u32 seq, u32 token) {
    return ipi_make(IPI_TYPE_HSM_START, seq, token);
}

static inline ipi_message_t hsm_boot_started_msg(u32 seq, u32 token) {
    return ipi_make(IPI_TYPE_HSM_STARTED, seq, token);
}

static inline ipi_message_t hsm_boot_ping_msg(u32 seq, u32 token) {
    return ipi_make(IPI_TYPE_HSM_PING, seq, token);
}

static inline ipi_message_t hsm_boot_pong_msg(u32 seq, u32 token) {
    return ipi_make(IPI_TYPE_HSM_PONG, seq, token);
}

#endif
