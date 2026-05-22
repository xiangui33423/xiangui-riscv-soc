#ifndef PLATFORM_IPI_H
#define PLATFORM_IPI_H

#include "platform/types.h"

typedef struct {
    u8  type;
    u8  seq;
    u16 value;
} ipi_message_t;

enum {
    IPI_TYPE_KICK         = 0x10,
    IPI_TYPE_ACK          = 0x11,
    IPI_TYPE_SHMEM_READY  = 0x20,
    IPI_TYPE_SHMEM_DONE   = 0x21,
    IPI_TYPE_HSM_START    = 0x30,
    IPI_TYPE_HSM_STARTED  = 0x31,
    IPI_TYPE_HSM_PING     = 0x32,
    IPI_TYPE_HSM_PONG     = 0x33
};

static inline ipi_message_t ipi_make(u32 type, u32 seq, u32 value) {
    ipi_message_t msg;
    msg.type = (u8)(type & 0xffu);
    msg.seq = (u8)(seq & 0xffu);
    msg.value = (u16)(value & 0xffffu);
    return msg;
}

static inline u32 ipi_encode(u32 type, u32 seq, u32 value) {
    return ((type & 0xffu) << 24) | ((seq & 0xffu) << 16) | (value & 0xffffu);
}

static inline u32 ipi_encode_message(ipi_message_t msg) {
    return ipi_encode(msg.type, msg.seq, msg.value);
}

static inline u32 ipi_type(u32 msg) {
    return (msg >> 24) & 0xffu;
}

static inline u32 ipi_seq(u32 msg) {
    return (msg >> 16) & 0xffu;
}

static inline u32 ipi_value(u32 msg) {
    return msg & 0xffffu;
}

static inline ipi_message_t ipi_decode_message(u32 msg_raw) {
    return ipi_make(ipi_type(msg_raw), ipi_seq(msg_raw), ipi_value(msg_raw));
}

static inline int ipi_message_matches(ipi_message_t msg, u32 type, u32 seq, u32 value) {
    return (msg.type == (u8)(type & 0xffu)) &&
           (msg.seq == (u8)(seq & 0xffu)) &&
           (msg.value == (u16)(value & 0xffffu));
}

#endif
