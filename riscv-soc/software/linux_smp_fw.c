#include "platform/csr.h"
#include "platform/hsm_boot.h"
#include "platform/host.h"
#include "platform/mailbox.h"
#include "platform/mailbox_ipi.h"
#include "platform/plic.h"
#include "platform/sbi_hsm.h"
#include "platform/shared_scratchpad.h"
#include "platform/trap_cause.h"
#include "platform/types.h"

#define PRIV_U 0ull
#define PRIV_S 1ull
#define PRIV_M 3ull

#define UART_BASE               0x60000000ull
#define UART_THR                0x00u
#define UART_LSR                0x14u
#define UART_LSR_THRE           0x20u

#define CLINT_BASE              0x60040000ull
#define CLINT_MTIMECMP          (CLINT_BASE + 0x4000ull)

#define KERNEL_ENTRY            0x80200000ull

#define SBI_EID_TIME            0x54494d45ull
#define SBI_EID_IPI             0x00735049ull
#define SBI_EID_RFENCE          0x52464e43ull
#define SBI_LEGACY_SET_TIMER    0ull

#define SBI_IMPL_ID             2ull
#define SBI_IMPL_VER            1ull

#define SBI_BASE_GET_IMPL_ID        1ull
#define SBI_BASE_GET_IMPL_VERSION   2ull
#define SBI_BASE_GET_MVENDORID      4ull
#define SBI_BASE_GET_MARCHID        5ull
#define SBI_BASE_GET_MIMPID         6ull

#define SBI_IPI_SEND_IPI            0ull

#define SBI_RFENCE_REMOTE_FENCE_I         0ull
#define SBI_RFENCE_REMOTE_SFENCE_VMA      1ull
#define SBI_RFENCE_REMOTE_SFENCE_VMA_ASID 2ull

#define MSTATUS_SIE_BIT         1
#define MSTATUS_MPIE_BIT        7
#define MSTATUS_SPP_BIT         8
#define MSTATUS_MPP_LSB         11
#define MSTATUS_MPP_MASK        (3ull << MSTATUS_MPP_LSB)
#define MSTATUS_MPRV_BIT        17
#define MSTATUS_SIE             (1ull << MSTATUS_SIE_BIT)
#define MSTATUS_SPIE            (1ull << 5)
#define MSTATUS_SPP             (1ull << MSTATUS_SPP_BIT)
#define MSTATUS_MPRV            (1ull << MSTATUS_MPRV_BIT)

#define MIDELEG_SSI_STI         0x22ull
#define MEDELEG_SMODE_MASK      0xB1FBull

#define CAUSE_USER_ECALL        8ull
#define CAUSE_SUPERVISOR_ECALL  9ull

#define OP_OPCODE               0x33u
#define OP32_OPCODE             0x3bu
#define AMO_OPCODE              0x2fu

#define MAILBOX_MSG_SBI_IPI             0x40u
#define MAILBOX_MSG_SBI_RFENCE_I        0x41u
#define MAILBOX_MSG_SBI_SFENCE_VMA      0x42u
#define MAILBOX_MSG_SBI_SFENCE_VMA_ASID 0x43u
#define MAILBOX_MSG_SBI_RFENCE_ACK      0x44u

#define SLOT_RFENCE_START_LO    16u
#define SLOT_RFENCE_START_HI    17u
#define SLOT_RFENCE_SIZE_LO     18u
#define SLOT_RFENCE_SIZE_HI     19u
#define SLOT_RFENCE_ASID_LO     20u
#define SLOT_RFENCE_ASID_HI     21u
#define SLOT_RFENCE_FID         22u

#define RFENCE_TIMEOUT          5000000u

#ifndef FW_HART_COUNT
#define FW_HART_COUNT           2u
#endif

#ifndef FW_LINEAR_NODE_MAP
#define FW_LINEAR_NODE_MAP      0u
#endif

#define MAX_HARTS               FW_HART_COUNT
#define MAX_SUPPORTED_HARTS     16u

#define SLOT_HART_STATE_BASE    32u
#define SLOT_HSM_TARGET_HART    48u
#define SLOT_HSM_START_ADDR_LO  49u
#define SLOT_HSM_START_ADDR_HI  50u
#define SLOT_HSM_OPAQUE_LO      51u
#define SLOT_HSM_OPAQUE_HI      52u
#define SLOT_RFENCE2_START_LO   53u
#define SLOT_RFENCE2_START_HI   54u
#define SLOT_RFENCE2_SIZE_LO    55u
#define SLOT_RFENCE2_SIZE_HI    56u
#define SLOT_RFENCE2_ASID_LO    57u
#define SLOT_RFENCE2_ASID_HI    58u
#define SLOT_RFENCE2_FID        59u

typedef struct fw_trap_frame {
    u64 ra;
    u64 sp;
    u64 gp;
    u64 tp;
    u64 t0;
    u64 t1;
    u64 t2;
    u64 s0;
    u64 s1;
    u64 a0;
    u64 a1;
    u64 a2;
    u64 a3;
    u64 a4;
    u64 a5;
    u64 a6;
    u64 a7;
    u64 s2;
    u64 s3;
    u64 s4;
    u64 s5;
    u64 s6;
    u64 s7;
    u64 s8;
    u64 s9;
    u64 s10;
    u64 s11;
    u64 t3;
    u64 t4;
    u64 t5;
    u64 t6;
} fw_trap_frame_t;

extern void fw_m_trap_entry(void);
extern void s_trap_entry(void);
extern void fw_enter_smode(void *entry, u64 arg0, u64 arg1);
extern char fw_dtb[];

static volatile u64 lr_addr_q[MAX_HARTS];
static volatile u64 lr_valid_q[MAX_HARTS];
static volatile u64 local_start_addr_q = 0ull;
static volatile u64 local_opaque_q = 0ull;
static volatile u32 local_start_pending_q = 0u;
static volatile u16 rfence_seq_q[MAX_HARTS];

static inline void wfi_local(void) { __asm__ volatile ("wfi" ::: "memory"); }

static inline void write_mstatus_local(u64 value) { __asm__ volatile ("csrw mstatus, %0" :: "r"(value)); }
static inline u64 read_mstatus_local(void) { u64 v; __asm__ volatile ("csrr %0, mstatus" : "=r"(v)); return v; }
static inline void write_medeleg_local(u64 value) { __asm__ volatile ("csrw medeleg, %0" :: "r"(value)); }
static inline void write_mideleg_local(u64 value) { __asm__ volatile ("csrw mideleg, %0" :: "r"(value)); }
static inline void write_stvec_local(u64 value) { __asm__ volatile ("csrw stvec, %0" :: "r"(value)); }
static inline u64 read_stvec_local(void) { u64 v; __asm__ volatile ("csrr %0, stvec" : "=r"(v)); return v; }
static inline void write_sepc_local(u64 value) { __asm__ volatile ("csrw sepc, %0" :: "r"(value)); }
static inline void write_scause_local(u64 value) { __asm__ volatile ("csrw scause, %0" :: "r"(value)); }
static inline void write_stval_local(u64 value) { __asm__ volatile ("csrw stval, %0" :: "r"(value)); }
static inline void set_sip_ssip(void) { u64 v = 1ull << 1; __asm__ volatile ("csrs sip, %0" :: "r"(v)); }

static inline volatile u32 *mmio32(u64 addr) {
    return (volatile u32 *)(unsigned long)addr;
}

static inline void shared_write_slot32(u32 slot, u32 value) {
    shared_write_word(slot, value);
    cpu_fence_rw_rw();
}

static inline void shared_write_slot64(u32 slot_lo, u64 value) {
    shared_write_slot32(slot_lo, (u32)(value & 0xffffffffu));
    shared_write_slot32(slot_lo + 1u, (u32)(value >> 32));
}

static inline u64 shared_read_slot64(u32 slot_lo) {
    u64 lo;
    u64 hi;
    cpu_fence_rw_rw();
    lo = (u64)shared_read_word(slot_lo);
    hi = (u64)shared_read_word(slot_lo + 1u);
    return lo | (hi << 32);
}

static inline u32 hart_slot(u64 hartid) {
    return (hartid < MAX_HARTS) ? (u32)hartid : 0u;
}

static inline int hart_is_valid(u64 hartid) {
    return hartid < MAX_HARTS;
}

static inline u32 hart_to_node_addr(u64 hartid) {
    if (!hart_is_valid(hartid))
        return 0u;

#if FW_LINEAR_NODE_MAP
    return (u32)((((u32)hartid) >> 2) << 4) | (((u32)hartid) & 3u);
#else
    if (hartid == NOC_HSM_PRIMARY_HARTID)
        return NOC_HSM_PRIMARY_NODE_ADDR;
    if (hartid == NOC_HSM_SECONDARY_HARTID)
        return NOC_HSM_SECONDARY_NODE_ADDR;
    return 0u;
#endif
}

static int node_addr_to_hart(u32 node_addr) {
    u32 hart;
    for (hart = 0u; hart < MAX_HARTS; ++hart) {
        if (hart_to_node_addr((u64)hart) == node_addr)
            return (int)hart;
    }
    return -1;
}

static inline void publish_hart_state(u64 hartid, u32 state) {
    if (hart_is_valid(hartid))
        shared_write_slot32(SLOT_HART_STATE_BASE + (u32)hartid, state);
}

static inline u32 read_hart_state(u64 hartid) {
    if (!hart_is_valid(hartid))
        return HSM_BOOT_STATE_RESET;
    return shared_read_word(SLOT_HART_STATE_BASE + (u32)hartid);
}

static inline u64 hart_sbi_state(u64 hartid) {
    u32 state = read_hart_state(hartid);

    if (state == HSM_BOOT_STATE_START_PENDING)
        return SBI_HSM_STATE_START_PENDING;
    if (state == HSM_BOOT_STATE_STARTED || state == HSM_BOOT_STATE_ONLINE)
        return SBI_HSM_STATE_STARTED;
    return SBI_HSM_STATE_STOPPED;
}

static void mailbox_send_to_node(u32 node_addr, ipi_message_t msg) {
    mailbox_set_dest(node_addr);
    mailbox_ipi_send_message_blocking(msg);
}

static void mailbox_send_to_hart(u64 hartid, ipi_message_t msg) {
    mailbox_send_to_node(hart_to_node_addr(hartid), msg);
}

static int any_remote_start_pending(void) {
    u32 hart;

    for (hart = 0u; hart < MAX_HARTS; ++hart) {
        if (read_hart_state((u64)hart) == HSM_BOOT_STATE_START_PENDING)
            return 1;
    }
    return 0;
}

static void fw_fail(u32 code) {
    hsm_boot_write_error(code);
    host_fail(code);
    for (;;)
        ;
}

static u64 *frame_reg_ptr(fw_trap_frame_t *tf, u32 regno) {
    switch (regno) {
    case 0:  return (u64 *)0;
    case 1:  return &tf->ra;
    case 2:  return &tf->sp;
    case 3:  return &tf->gp;
    case 4:  return &tf->tp;
    case 5:  return &tf->t0;
    case 6:  return &tf->t1;
    case 7:  return &tf->t2;
    case 8:  return &tf->s0;
    case 9:  return &tf->s1;
    case 10: return &tf->a0;
    case 11: return &tf->a1;
    case 12: return &tf->a2;
    case 13: return &tf->a3;
    case 14: return &tf->a4;
    case 15: return &tf->a5;
    case 16: return &tf->a6;
    case 17: return &tf->a7;
    case 18: return &tf->s2;
    case 19: return &tf->s3;
    case 20: return &tf->s4;
    case 21: return &tf->s5;
    case 22: return &tf->s6;
    case 23: return &tf->s7;
    case 24: return &tf->s8;
    case 25: return &tf->s9;
    case 26: return &tf->s10;
    case 27: return &tf->s11;
    case 28: return &tf->t3;
    case 29: return &tf->t4;
    case 30: return &tf->t5;
    case 31: return &tf->t6;
    default: return (u64 *)0;
    }
}

static u64 frame_get_reg(fw_trap_frame_t *tf, u32 regno) {
    u64 *ptr = frame_reg_ptr(tf, regno);
    return ptr ? *ptr : 0ull;
}

static void frame_set_reg(fw_trap_frame_t *tf, u32 regno, u64 value) {
    u64 *ptr = frame_reg_ptr(tf, regno);
    if (ptr)
        *ptr = value;
}

static void frame_set_a0_a1(fw_trap_frame_t *tf, u64 a0, u64 a1) {
    tf->a0 = a0;
    tf->a1 = a1;
}

static u64 sext32(u32 value) {
    return (value & 0x80000000u) ? (0xffffffff00000000ull | (u64)value) : (u64)value;
}

static u64 mask32(u64 value) {
    return (u64)((u32)value);
}

static int lt_s64(u64 a, u64 b) {
    u64 sa = a >> 63;
    u64 sb = b >> 63;
    return (sa != sb) ? (sa > sb) : (a < b);
}

static int lt_s32(u32 a, u32 b) {
    u32 sa = a >> 31;
    u32 sb = b >> 31;
    return (sa != sb) ? (sa > sb) : (a < b);
}

typedef struct wide_u128 {
    u64 hi;
    u64 lo;
} wide_u128_t;

static wide_u128_t wide_add(wide_u128_t a, wide_u128_t b) {
    wide_u128_t out;
    out.lo = a.lo + b.lo;
    out.hi = a.hi + b.hi + (out.lo < a.lo ? 1ull : 0ull);
    return out;
}

static wide_u128_t wide_neg(wide_u128_t a) {
    wide_u128_t out;
    out.lo = ~a.lo + 1ull;
    out.hi = ~a.hi + (out.lo == 0ull ? 1ull : 0ull);
    return out;
}

static wide_u128_t mul_wide_u64(u64 a, u64 b) {
    wide_u128_t acc = {0ull, 0ull};
    wide_u128_t cur = {0ull, a};
    u32 i;

    for (i = 0; i < 64u; ++i) {
        if (b & 1ull)
            acc = wide_add(acc, cur);

        b >>= 1;
        cur.hi = (cur.hi << 1) | (cur.lo >> 63);
        cur.lo <<= 1;
    }

    return acc;
}

static u64 abs_u64_twos(u64 value, int *neg) {
    if (value >> 63) {
        *neg = 1;
        return (~value) + 1ull;
    }
    *neg = 0;
    return value;
}

static u64 udiv64(u64 dividend, u64 divisor, u64 *remainder) {
    u64 quotient = 0ull;
    u64 rem = 0ull;
    int bit;

    if (divisor == 0ull) {
        if (remainder)
            *remainder = dividend;
        return ~0ull;
    }

    for (bit = 63; bit >= 0; --bit) {
        rem = (rem << 1) | ((dividend >> (u32)bit) & 1ull);
        if (rem >= divisor) {
            rem -= divisor;
            quotient |= (1ull << (u32)bit);
        }
    }

    if (remainder)
        *remainder = rem;
    return quotient;
}

static u32 udiv32(u32 dividend, u32 divisor, u32 *remainder) {
    u32 quotient = 0u;
    u32 rem = 0u;
    int bit;

    if (divisor == 0u) {
        if (remainder)
            *remainder = dividend;
        return 0xffffffffu;
    }

    for (bit = 31; bit >= 0; --bit) {
        rem = (u32)((rem << 1) | ((dividend >> (u32)bit) & 1u));
        if (rem >= divisor) {
            rem = (u32)(rem - divisor);
            quotient |= (1u << (u32)bit);
        }
    }

    if (remainder)
        *remainder = rem;
    return quotient;
}

static u64 mul_emulate(u64 lhs, u64 rhs, u32 funct3, int is_word) {
    if (is_word) {
        u32 a32 = (u32)lhs;
        u32 b32 = (u32)rhs;
        wide_u128_t prod = mul_wide_u64(sext32(a32), sext32(b32));
        return sext32((u32)prod.lo);
    }

    if (funct3 == 0u) {
        return mul_wide_u64(lhs, rhs).lo;
    } else if (funct3 == 1u) {
        int neg_a, neg_b;
        wide_u128_t prod = mul_wide_u64(abs_u64_twos(lhs, &neg_a), abs_u64_twos(rhs, &neg_b));
        if (neg_a ^ neg_b)
            prod = wide_neg(prod);
        return prod.hi;
    } else if (funct3 == 2u) {
        int neg_a;
        wide_u128_t prod = mul_wide_u64(abs_u64_twos(lhs, &neg_a), rhs);
        if (neg_a)
            prod = wide_neg(prod);
        return prod.hi;
    }

    return mul_wide_u64(lhs, rhs).hi;
}

static u64 div_emulate(u64 lhs, u64 rhs, u32 funct3, int is_word) {
    if (is_word) {
        u32 a = (u32)lhs;
        u32 b = (u32)rhs;
        if (funct3 == 5u || funct3 == 7u) {
            u32 rem;
            u32 quo = udiv32(a, b, &rem);
            return sext32((funct3 == 5u) ? quo : rem);
        } else {
            u32 abs_a, abs_b, rem;
            int neg_a = 0, neg_b = 0;
            if (b == 0u)
                return sext32((funct3 == 4u) ? 0xffffffffu : a);
            if (a == 0x80000000u && b == 0xffffffffu)
                return sext32((funct3 == 4u) ? 0x80000000u : 0u);
            abs_a = (a & 0x80000000u) ? (~a + 1u) : a;
            abs_b = (b & 0x80000000u) ? (~b + 1u) : b;
            neg_a = (a >> 31) != 0u;
            neg_b = (b >> 31) != 0u;
            {
                u32 quo = udiv32(abs_a, abs_b, &rem);
                if (funct3 == 4u) {
                    if (neg_a ^ neg_b)
                        quo = ~quo + 1u;
                    return sext32(quo);
                }
                if (neg_a)
                    rem = ~rem + 1u;
                return sext32(rem);
            }
        }
    }

    if (funct3 == 5u || funct3 == 7u) {
        u64 rem;
        u64 quo = udiv64(lhs, rhs, &rem);
        return (funct3 == 5u) ? quo : rem;
    } else {
        int neg_a = 0, neg_b = 0;
        u64 abs_a, abs_b, rem, quo;
        if (rhs == 0ull)
            return (funct3 == 4u) ? ~0ull : lhs;
        if (lhs == 0x8000000000000000ull && rhs == ~0ull)
            return (funct3 == 4u) ? 0x8000000000000000ull : 0ull;
        abs_a = abs_u64_twos(lhs, &neg_a);
        abs_b = abs_u64_twos(rhs, &neg_b);
        quo = udiv64(abs_a, abs_b, &rem);
        if (funct3 == 4u) {
            if (neg_a ^ neg_b)
                quo = ~quo + 1ull;
            return quo;
        }
        if (neg_a)
            rem = ~rem + 1ull;
        return rem;
    }
}

static u64 mstatus_set_mprv(void) {
    u64 old = read_mstatus_local();
    write_mstatus_local(old | MSTATUS_MPRV);
    return old;
}

static void mstatus_restore(u64 old) {
    write_mstatus_local(old);
}

static u64 mprv_load64(u64 addr) {
    u64 old = mstatus_set_mprv();
    u64 value = *(volatile u64 *)(unsigned long)addr;
    mstatus_restore(old);
    return value;
}

static u32 mprv_load32(u64 addr) {
    u64 old = mstatus_set_mprv();
    u32 value = *(volatile u32 *)(unsigned long)addr;
    mstatus_restore(old);
    return value;
}

static void mprv_store64(u64 addr, u64 value) {
    u64 old = mstatus_set_mprv();
    *(volatile u64 *)(unsigned long)addr = value;
    mstatus_restore(old);
}

static void mprv_store32(u64 addr, u32 value) {
    u64 old = mstatus_set_mprv();
    *(volatile u32 *)(unsigned long)addr = value;
    mstatus_restore(old);
}

static void uart_putchar(u64 ch) {
    volatile u32 *lsr = mmio32(UART_BASE + UART_LSR);
    volatile u32 *thr = mmio32(UART_BASE + UART_THR);

    while ((*lsr & UART_LSR_THRE) == 0u)
        ;
    *thr = (u32)ch;
}

static void uart_puts(const char *s) {
    while (*s != '\0')
        uart_putchar((u64)(u8)*s++);
}

static void uart_puthex4(u32 value) {
    static const char hex[] = "0123456789abcdef";
    uart_putchar((u64)hex[value & 0xfu]);
}

static void uart_puthex32(u32 value) {
    int shift;
    for (shift = 28; shift >= 0; shift -= 4)
        uart_puthex4((u32)(value >> (u32)shift));
}

static void uart_puthex64(u64 value) {
    uart_puthex32((u32)(value >> 32));
    uart_puthex32((u32)value);
}

static void fw_trace_hsm(const char *tag, u64 hartid, u64 arg1, u64 arg2) {
#if FW_HART_COUNT > 2u
    uart_puts("\n[fw-hsm] ");
    uart_puts(tag);
    uart_puts(" hart=");
    uart_puthex64(hartid);
    uart_puts(" a1=");
    uart_puthex64(arg1);
    uart_puts(" a2=");
    uart_puthex64(arg2);
    uart_puts("\n");
#else
    (void)tag;
    (void)hartid;
    (void)arg1;
    (void)arg2;
#endif
}

static void sbi_set_timer(u64 stime_value) {
    volatile u32 *mtimecmp_lo = mmio32(CLINT_MTIMECMP + 0u);
    volatile u32 *mtimecmp_hi = mmio32(CLINT_MTIMECMP + 4u);

    *mtimecmp_lo = 0xffffffffu;
    *mtimecmp_hi = (u32)(stime_value >> 32);
    *mtimecmp_lo = (u32)stime_value;
}

static void advance_mepc(void) {
    csr_write_mepc(csr_read_mepc() + 4ull);
}

static void bounce_to_s_trap(u64 cause, u64 tval) {
    u64 mstatus = read_mstatus_local();
    u64 prev_priv = (mstatus & MSTATUS_MPP_MASK) >> MSTATUS_MPP_LSB;
    u64 stvec = read_stvec_local() & ~0x3ull;

    write_sepc_local(csr_read_mepc());
    write_scause_local(cause);
    write_stval_local(tval);

    if (mstatus & MSTATUS_SIE)
        mstatus |= MSTATUS_SPIE;
    else
        mstatus &= ~MSTATUS_SPIE;
    mstatus &= ~MSTATUS_SIE;
    if (prev_priv != PRIV_U)
        mstatus |= MSTATUS_SPP;
    else
        mstatus &= ~MSTATUS_SPP;
    mstatus &= ~MSTATUS_MPP_MASK;
    mstatus |= (PRIV_S << MSTATUS_MPP_LSB);

    write_mstatus_local(mstatus);
    csr_write_mepc(stvec);
}

static int decode_target_harts(u64 current_hart, u64 hmask, u64 hbase, int *target_self, u32 *target_remote_mask) {
    u32 bit;
    int any = 0;

    *target_self = 0;
    *target_remote_mask = 0u;
    for (bit = 0; bit < 64u; ++bit) {
        if (hmask & (1ull << bit)) {
            u64 hart = hbase + bit;
            if (!hart_is_valid(hart))
                return 0;
            if (hart == current_hart)
                *target_self = 1;
            else
                *target_remote_mask |= (1u << (u32)hart);
            any = 1;
        }
    }

    return any || (hmask == 0ull);
}

static void local_rfence(u64 fid, u64 start, u64 size, u64 asid) {
    (void)start;
    (void)size;
    (void)asid;

    if (fid == SBI_RFENCE_REMOTE_FENCE_I) {
        __asm__ volatile ("fence.i" ::: "memory");
    } else if (fid == SBI_RFENCE_REMOTE_SFENCE_VMA || fid == SBI_RFENCE_REMOTE_SFENCE_VMA_ASID) {
        __asm__ volatile ("sfence.vma x0, x0" ::: "memory");
    }
}

static u32 rfence_type_from_fid(u64 fid) {
    if (fid == SBI_RFENCE_REMOTE_FENCE_I)
        return MAILBOX_MSG_SBI_RFENCE_I;
    if (fid == SBI_RFENCE_REMOTE_SFENCE_VMA)
        return MAILBOX_MSG_SBI_SFENCE_VMA;
    return MAILBOX_MSG_SBI_SFENCE_VMA_ASID;
}

static u16 next_rfence_seq(u64 hartid) {
    u32 slot = hart_slot(hartid);
    u16 seq = (u16)(rfence_seq_q[slot] + 1u);
    if (seq == 0u)
        seq = 1u;
    rfence_seq_q[slot] = seq;
    return seq;
}

static int process_mailbox_packet(const mailbox_ipi_packet_t *packet, u16 *ack_seq_out, u32 *ack_src_mask_out) {
    u64 hartid = csr_read_mhartid();
    int src_hart = node_addr_to_hart(packet->packet.src);

    hsm_boot_record_message(packet->packet.data);
    if (src_hart < 0)
        fw_fail(0x81u);

    switch (packet->msg.type) {
    case IPI_TYPE_HSM_START: {
        u64 target_hart;

        if (!ipi_message_matches(packet->msg, IPI_TYPE_HSM_START, NOC_HSM_START_SEQ, NOC_HSM_START_TOKEN))
            fw_fail(0x82u);

        target_hart = (u64)shared_read_word(SLOT_HSM_TARGET_HART);
        if (target_hart != hartid)
            fw_fail(0x83u);

        local_start_addr_q = shared_read_slot64(SLOT_HSM_START_ADDR_LO);
        local_opaque_q = shared_read_slot64(SLOT_HSM_OPAQUE_LO);
        if (local_start_addr_q == 0ull)
            fw_fail(0x84u);

        local_start_pending_q = 1u;
        return 0;
    }

    case MAILBOX_MSG_SBI_IPI:
        set_sip_ssip();
        return 0;

    case MAILBOX_MSG_SBI_RFENCE_I:
    case MAILBOX_MSG_SBI_SFENCE_VMA:
    case MAILBOX_MSG_SBI_SFENCE_VMA_ASID: {
        u64 fid = (u64)shared_read_word(SLOT_RFENCE2_FID);
        u64 start = shared_read_slot64(SLOT_RFENCE2_START_LO);
        u64 size = shared_read_slot64(SLOT_RFENCE2_SIZE_LO);
        u64 asid = shared_read_slot64(SLOT_RFENCE2_ASID_LO);
        local_rfence(fid, start, size, asid);
        mailbox_send_to_node(packet->packet.src, ipi_make(MAILBOX_MSG_SBI_RFENCE_ACK, packet->msg.seq, 0u));
        return 0;
    }

    case MAILBOX_MSG_SBI_RFENCE_ACK:
        if (ack_seq_out)
            *ack_seq_out = packet->msg.seq;
        if (ack_src_mask_out)
            *ack_src_mask_out = 1u << (u32)src_hart;
        return 1;

    default:
        fw_fail(0x85u);
        return 0;
    }
}

static u64 wait_for_rfence_ack(u16 expect_seq, u32 pending_mask) {
    u32 timeout;

    for (timeout = 0u; timeout < RFENCE_TIMEOUT && pending_mask != 0u; ++timeout) {
        mailbox_ipi_packet_t packet;
        if (mailbox_ipi_try_recv(&packet)) {
            u16 ack_seq = 0u;
            u32 ack_src_mask = 0u;
            int got_ack = process_mailbox_packet(&packet, &ack_seq, &ack_src_mask);
            if (got_ack && ack_seq == expect_seq)
                pending_mask &= ~ack_src_mask;
        }
    }

    return (pending_mask == 0u) ? SBI_SUCCESS : SBI_ERR_FAILED;
}

static void handle_sbi_base(fw_trap_frame_t *tf) {
    u64 fid = tf->a6;

    if (fid == SBI_BASE_GET_SPEC_VERSION) {
        frame_set_a0_a1(tf, SBI_SUCCESS, SBI_SPEC_VERSION);
    } else if (fid == SBI_BASE_GET_IMPL_ID) {
        frame_set_a0_a1(tf, SBI_SUCCESS, SBI_IMPL_ID);
    } else if (fid == SBI_BASE_GET_IMPL_VERSION) {
        frame_set_a0_a1(tf, SBI_SUCCESS, SBI_IMPL_VER);
    } else if (fid == SBI_BASE_PROBE_EXTENSION) {
        u64 probe = tf->a0;
        u64 supported = 0ull;

        if (probe == SBI_EID_BASE ||
            probe == SBI_EID_TIME ||
            probe == SBI_EID_HSM ||
            probe == SBI_EID_IPI ||
            probe == SBI_EID_RFENCE ||
            probe == SBI_LEGACY_CONSOLE_PUTCHAR)
            supported = 1ull;
        frame_set_a0_a1(tf, SBI_SUCCESS, supported);
    } else if (fid == SBI_BASE_GET_MVENDORID || fid == SBI_BASE_GET_MARCHID || fid == SBI_BASE_GET_MIMPID) {
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
    } else {
        frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    }

    advance_mepc();
}

static void handle_sbi_hsm(fw_trap_frame_t *tf) {
    u64 hartid = tf->a0;
    u64 current_hart = csr_read_mhartid();

    if (tf->a6 == SBI_HSM_HART_GET_STATUS) {
        fw_trace_hsm("status", hartid, 0ull, 0ull);
        if (hart_is_valid(hartid))
            frame_set_a0_a1(tf, SBI_SUCCESS, hart_sbi_state(hartid));
        else
            frame_set_a0_a1(tf, SBI_ERR_INVALID_PARAM, 0ull);
        advance_mepc();
        return;
    }

    if (tf->a6 == SBI_HSM_HART_START) {
        fw_trace_hsm("start", hartid, tf->a1, tf->a2);
        if (!hart_is_valid(hartid)) {
            frame_set_a0_a1(tf, SBI_ERR_INVALID_PARAM, 0ull);
            advance_mepc();
            return;
        }
        if (hartid == current_hart) {
            frame_set_a0_a1(tf, SBI_ERR_ALREADY_AVAILABLE, 0ull);
            advance_mepc();
            return;
        }
        if (tf->a1 == 0ull) {
            frame_set_a0_a1(tf, SBI_ERR_INVALID_ADDRESS, 0ull);
            advance_mepc();
            return;
        }
        if (hart_sbi_state(hartid) != SBI_HSM_STATE_STOPPED) {
            frame_set_a0_a1(tf, SBI_ERR_ALREADY_AVAILABLE, 0ull);
            advance_mepc();
            return;
        }
        if (any_remote_start_pending()) {
            frame_set_a0_a1(tf, SBI_ERR_DENIED, 0ull);
            advance_mepc();
            return;
        }

        shared_write_slot32(SLOT_HSM_TARGET_HART, (u32)hartid);
        shared_write_slot64(SLOT_HSM_START_ADDR_LO, tf->a1);
        shared_write_slot64(SLOT_HSM_OPAQUE_LO, tf->a2);
        publish_hart_state(hartid, HSM_BOOT_STATE_START_PENDING);
        mailbox_send_to_hart(hartid, hsm_boot_start_msg(NOC_HSM_START_SEQ, NOC_HSM_START_TOKEN));
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        advance_mepc();
        return;
    }

    frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    advance_mepc();
}

static void handle_sbi_ipi(fw_trap_frame_t *tf) {
    u64 current_hart = csr_read_mhartid();
    int target_self;
    u32 target_remote_mask;
    u32 hart;

    if (tf->a6 != SBI_IPI_SEND_IPI) {
        frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
        advance_mepc();
        return;
    }

    if (!decode_target_harts(current_hart, tf->a0, tf->a1, &target_self, &target_remote_mask)) {
        frame_set_a0_a1(tf, SBI_ERR_INVALID_PARAM, 0ull);
        advance_mepc();
        return;
    }

    if (target_self)
        set_sip_ssip();
    for (hart = 0u; hart < MAX_HARTS; ++hart) {
        if (target_remote_mask & (1u << hart))
            mailbox_send_to_hart((u64)hart, ipi_make(MAILBOX_MSG_SBI_IPI, 0u, 0u));
    }

    frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
    advance_mepc();
}

static void handle_sbi_rfence(fw_trap_frame_t *tf) {
    u64 fid = tf->a6;
    u64 current_hart = csr_read_mhartid();
    int target_self;
    u32 target_remote_mask;
    int irq_enabled;
    u64 rc = SBI_SUCCESS;
    u32 hart;

    if (fid != SBI_RFENCE_REMOTE_FENCE_I &&
        fid != SBI_RFENCE_REMOTE_SFENCE_VMA &&
        fid != SBI_RFENCE_REMOTE_SFENCE_VMA_ASID) {
        frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
        advance_mepc();
        return;
    }

    if (!decode_target_harts(current_hart, tf->a0, tf->a1, &target_self, &target_remote_mask)) {
        frame_set_a0_a1(tf, SBI_ERR_INVALID_PARAM, 0ull);
        advance_mepc();
        return;
    }

    if (target_self)
        local_rfence(fid, tf->a2, tf->a3, tf->a4);

    if (target_remote_mask != 0u) {
        u16 seq = next_rfence_seq(current_hart);
        irq_enabled = mailbox_irq_enabled();
        if (irq_enabled)
            mailbox_disable_irq();

        shared_write_slot64(SLOT_RFENCE2_START_LO, tf->a2);
        shared_write_slot64(SLOT_RFENCE2_SIZE_LO, tf->a3);
        shared_write_slot64(SLOT_RFENCE2_ASID_LO, tf->a4);
        shared_write_slot32(SLOT_RFENCE2_FID, (u32)fid);
        for (hart = 0u; hart < MAX_HARTS; ++hart) {
            if (target_remote_mask & (1u << hart))
                mailbox_send_to_hart((u64)hart, ipi_make(rfence_type_from_fid(fid), seq, 0u));
        }
        rc = wait_for_rfence_ack(seq, target_remote_mask);

        if (irq_enabled)
            mailbox_enable_irq();
    }

    frame_set_a0_a1(tf, rc, 0ull);
    advance_mepc();
}

static void handle_sbi_ecall(fw_trap_frame_t *tf) {
    u64 ext = tf->a7;
    u64 fid = tf->a6;

    if (ext == SBI_EID_BASE) {
        handle_sbi_base(tf);
        return;
    }

    if (ext == SBI_EID_TIME || ext == SBI_LEGACY_SET_TIMER) {
        if (ext == SBI_EID_TIME && fid != 0ull) {
            frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
        } else {
            sbi_set_timer(tf->a0);
            frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        }
        advance_mepc();
        return;
    }

    if (ext == SBI_LEGACY_CONSOLE_PUTCHAR) {
        uart_putchar(tf->a0);
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        advance_mepc();
        return;
    }

    if (ext == SBI_EID_HSM) {
        handle_sbi_hsm(tf);
        return;
    }

    if (ext == SBI_EID_IPI) {
        handle_sbi_ipi(tf);
        return;
    }

    if (ext == SBI_EID_RFENCE) {
        handle_sbi_rfence(tf);
        return;
    }

    frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
    advance_mepc();
}

static void handle_m_ext(fw_trap_frame_t *tf, u32 inst) {
    u32 opcode = inst & 0x7fu;
    u32 rd = (inst >> 7) & 0x1fu;
    u32 funct3 = (inst >> 12) & 0x7u;
    u32 rs1 = (inst >> 15) & 0x1fu;
    u32 rs2 = (inst >> 20) & 0x1fu;
    u64 lhs = frame_get_reg(tf, rs1);
    u64 rhs = frame_get_reg(tf, rs2);
    u64 result;

    if (opcode == OP32_OPCODE && (funct3 >= 1u && funct3 <= 3u)) {
        bounce_to_s_trap(CSR_MCAUSE_ILLEGAL_INSN, (u64)inst);
    } else {
        if (funct3 <= 3u)
            result = mul_emulate(lhs, rhs, funct3, opcode == OP32_OPCODE);
        else
            result = div_emulate(lhs, rhs, funct3, opcode == OP32_OPCODE);
        frame_set_reg(tf, rd, result);
        advance_mepc();
    }
}

static void handle_amo(fw_trap_frame_t *tf, u32 inst) {
    u32 rd = (inst >> 7) & 0x1fu;
    u32 funct3 = (inst >> 12) & 0x7u;
    u32 rs1 = (inst >> 15) & 0x1fu;
    u32 rs2 = (inst >> 20) & 0x1fu;
    u32 funct5 = (inst >> 27) & 0x1fu;
    u64 hartid = csr_read_mhartid();
    u32 slot = hart_slot(hartid);
    u64 addr = frame_get_reg(tf, rs1);
    u64 src = frame_get_reg(tf, rs2);

    if (funct3 == 2u) {
        u32 oldv = mprv_load32(addr);
        u32 newv = oldv;

        if (funct5 == 0x02u) {
            lr_valid_q[slot] = 1ull;
            lr_addr_q[slot] = addr;
            frame_set_reg(tf, rd, sext32(oldv));
            advance_mepc();
            return;
        }

        if (funct5 == 0x03u) {
            if (lr_valid_q[slot] && lr_addr_q[slot] == addr) {
                mprv_store32(addr, (u32)src);
                frame_set_reg(tf, rd, 0ull);
            } else {
                frame_set_reg(tf, rd, 1ull);
            }
            lr_valid_q[slot] = 0ull;
            advance_mepc();
            return;
        }

        if (funct5 == 0x01u)
            newv = (u32)src;
        else if (funct5 == 0x00u)
            newv = oldv + (u32)src;
        else if (funct5 == 0x04u)
            newv = oldv ^ (u32)src;
        else if (funct5 == 0x08u)
            newv = oldv | (u32)src;
        else if (funct5 == 0x0cu)
            newv = oldv & (u32)src;
        else if (funct5 == 0x10u)
            newv = lt_s32(oldv, (u32)src) ? oldv : (u32)src;
        else if (funct5 == 0x14u)
            newv = lt_s32(oldv, (u32)src) ? (u32)src : oldv;
        else if (funct5 == 0x18u)
            newv = (oldv < (u32)src) ? oldv : (u32)src;
        else if (funct5 == 0x1cu)
            newv = (oldv < (u32)src) ? (u32)src : oldv;
        else {
            bounce_to_s_trap(CSR_MCAUSE_ILLEGAL_INSN, (u64)inst);
            return;
        }

        mprv_store32(addr, newv);
        lr_valid_q[slot] = 0ull;
        frame_set_reg(tf, rd, sext32(oldv));
        advance_mepc();
        return;
    }

    if (funct3 == 3u) {
        u64 oldv = mprv_load64(addr);
        u64 newv = oldv;

        if (funct5 == 0x02u) {
            lr_valid_q[slot] = 1ull;
            lr_addr_q[slot] = addr;
            frame_set_reg(tf, rd, oldv);
            advance_mepc();
            return;
        }

        if (funct5 == 0x03u) {
            if (lr_valid_q[slot] && lr_addr_q[slot] == addr) {
                mprv_store64(addr, src);
                frame_set_reg(tf, rd, 0ull);
            } else {
                frame_set_reg(tf, rd, 1ull);
            }
            lr_valid_q[slot] = 0ull;
            advance_mepc();
            return;
        }

        if (funct5 == 0x01u)
            newv = src;
        else if (funct5 == 0x00u)
            newv = oldv + src;
        else if (funct5 == 0x04u)
            newv = oldv ^ src;
        else if (funct5 == 0x08u)
            newv = oldv | src;
        else if (funct5 == 0x0cu)
            newv = oldv & src;
        else if (funct5 == 0x10u)
            newv = lt_s64(oldv, src) ? oldv : src;
        else if (funct5 == 0x14u)
            newv = lt_s64(oldv, src) ? src : oldv;
        else if (funct5 == 0x18u)
            newv = (oldv < src) ? oldv : src;
        else if (funct5 == 0x1cu)
            newv = (oldv < src) ? src : oldv;
        else {
            bounce_to_s_trap(CSR_MCAUSE_ILLEGAL_INSN, (u64)inst);
            return;
        }

        mprv_store64(addr, newv);
        lr_valid_q[slot] = 0ull;
        frame_set_reg(tf, rd, oldv);
        advance_mepc();
        return;
    }

    bounce_to_s_trap(CSR_MCAUSE_ILLEGAL_INSN, (u64)inst);
}

void fw_m_trap_dispatch(fw_trap_frame_t *tf) {
    u64 cause = csr_read_mcause();
    u64 tval = csr_read_mtval();
    u64 mstatus = read_mstatus_local();
    u64 prev_priv = (mstatus & MSTATUS_MPP_MASK) >> MSTATUS_MPP_LSB;
    u32 inst = (u32)tval;
    u32 opcode = inst & 0x7fu;
    u32 funct7 = (inst >> 25) & 0x7fu;

    if (cause == CAUSE_SUPERVISOR_ECALL) {
        handle_sbi_ecall(tf);
        return;
    }

    if (cause == CSR_MCAUSE_MEI) {
        mailbox_ipi_packet_t packet;
        u32 source_id = 0u;

        if (!mailbox_ipi_claim_plic_m(cause, &packet, &source_id))
            fw_fail(0x87u);
        if (source_id != PLIC_SOURCE_MAILBOX)
            fw_fail(0x88u);
        (void)process_mailbox_packet(&packet, (u16 *)0, (u32 *)0);
        return;
    }

    if (cause == CSR_MCAUSE_ILLEGAL_INSN) {
        if (opcode == AMO_OPCODE) {
            handle_amo(tf, inst);
            return;
        }

        if ((opcode == OP_OPCODE || opcode == OP32_OPCODE) && funct7 == 0x01u) {
            handle_m_ext(tf, inst);
            return;
        }

        if (prev_priv != PRIV_M) {
            bounce_to_s_trap(cause, tval);
            return;
        }
    }

    fw_fail((u32)(0xe0000000ull | mask32(cause)));
}

int main(void) {
    u64 hartid = csr_read_mhartid();
    u32 hart;

    csr_write_mtvec((u64)(unsigned long)fw_m_trap_entry);
    write_stvec_local((u64)(unsigned long)s_trap_entry);
    write_medeleg_local(MEDELEG_SMODE_MASK);
    write_mideleg_local(MIDELEG_SSI_STI);

    if (!hart_is_valid(hartid))
        fw_fail(0x89u);

    if (hartid == NOC_HSM_PRIMARY_HARTID) {
        mailbox_ipi_init((MAX_HARTS > 1u) ? hart_to_node_addr(1ull) : hart_to_node_addr(0ull), 1);
        plic_init_mailbox_m();
        csr_set_mie(CSR_MIE_MEIE);
        hsm_boot_write_error(0u);
        for (hart = 0u; hart < MAX_HARTS; ++hart)
            publish_hart_state((u64)hart, HSM_BOOT_STATE_RESET);
        publish_hart_state(hartid, HSM_BOOT_STATE_STARTED);

#if FW_HART_COUNT == 2u
        hsm_boot_write_target_hart(0u);
        hsm_boot_write_start_addr(0ull);
        hsm_boot_write_opaque(0ull);
        hsm_boot_write_observed_start_addr(0ull);
        hsm_boot_write_observed_opaque(0ull);
        hsm_boot_publish_state(HSM_BOOT_STATE_RESET);
#endif
        fw_enter_smode((void *)KERNEL_ENTRY, hartid, (u64)(unsigned long)fw_dtb);
    }

    mailbox_ipi_init(hart_to_node_addr(NOC_HSM_PRIMARY_HARTID), 1);
    plic_init_mailbox_m();
    csr_set_mie(CSR_MIE_MEIE);
    csr_set_mstatus(CSR_MSTATUS_MIE);
    publish_hart_state(hartid, HSM_BOOT_STATE_PARKED);

#if FW_HART_COUNT == 2u
    if (hartid == NOC_HSM_SECONDARY_HARTID)
        hsm_boot_publish_state(HSM_BOOT_STATE_PARKED);
#endif

    while (local_start_pending_q == 0u)
        wfi_local();

    publish_hart_state(hartid, HSM_BOOT_STATE_STARTED);

#if FW_HART_COUNT == 2u
    if (hartid == NOC_HSM_SECONDARY_HARTID)
        hsm_boot_publish_state(HSM_BOOT_STATE_STARTED);
#endif
    fw_enter_smode((void *)(unsigned long)local_start_addr_q, hartid, local_opaque_q);

    fw_fail(0x8au);
    return 0;
}
