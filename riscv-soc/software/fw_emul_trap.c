#include "platform/host.h"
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

#define SBI_EID_BASE            0x10ull
#define SBI_EID_TIME            0x54494d45ull
#define SBI_LEGACY_SET_TIMER    0ull
#define SBI_LEGACY_CONSOLE_PUTCHAR 1ull

#define SBI_SUCCESS             0ull
#define SBI_ERR_NOT_SUPP        (~1ull) /* -2 as signed */
#define SBI_SPEC_VERSION        0x02000000ull
#define SBI_IMPL_ID             1ull
#define SBI_IMPL_VER            1ull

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

#define CAUSE_USER_ECALL        8ull
#define CAUSE_SUPERVISOR_ECALL  9ull

#define OP_OPCODE               0x33u
#define OP32_OPCODE             0x3bu
#define AMO_OPCODE              0x2fu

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

static volatile u64 lr_addr_q;
static volatile u64 lr_valid_q;

static inline void csr_write_mepc(u64 value) { __asm__ volatile ("csrw mepc, %0" :: "r"(value)); }
static inline u64 csr_read_mepc(void) { u64 v; __asm__ volatile ("csrr %0, mepc" : "=r"(v)); return v; }
static inline u64 csr_read_mcause(void) { u64 v; __asm__ volatile ("csrr %0, mcause" : "=r"(v)); return v; }
static inline u64 csr_read_mtval(void) { u64 v; __asm__ volatile ("csrr %0, mtval" : "=r"(v)); return v; }
static inline u64 csr_read_mstatus(void) { u64 v; __asm__ volatile ("csrr %0, mstatus" : "=r"(v)); return v; }
static inline void csr_write_mstatus(u64 value) { __asm__ volatile ("csrw mstatus, %0" :: "r"(value)); }
static inline u64 csr_read_stvec(void) { u64 v; __asm__ volatile ("csrr %0, stvec" : "=r"(v)); return v; }
static inline void csr_write_sepc(u64 value) { __asm__ volatile ("csrw sepc, %0" :: "r"(value)); }
static inline void csr_write_scause(u64 value) { __asm__ volatile ("csrw scause, %0" :: "r"(value)); }
static inline void csr_write_stval(u64 value) { __asm__ volatile ("csrw stval, %0" :: "r"(value)); }

static inline volatile u32 *mmio32(u64 addr) {
    return (volatile u32 *)(unsigned long)addr;
}

static void fw_fail(u32 code) {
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
    u64 old = csr_read_mstatus();
    csr_write_mstatus(old | MSTATUS_MPRV);
    return old;
}

static void mstatus_restore(u64 old) {
    csr_write_mstatus(old);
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
    u64 mstatus = csr_read_mstatus();
    u64 prev_priv = (mstatus & MSTATUS_MPP_MASK) >> MSTATUS_MPP_LSB;
    u64 stvec = csr_read_stvec() & ~0x3ull;

    csr_write_sepc(csr_read_mepc());
    csr_write_scause(cause);
    csr_write_stval(tval);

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

    csr_write_mstatus(mstatus);
    csr_write_mepc(stvec);
}

static void handle_sbi_ecall(fw_trap_frame_t *tf) {
    u64 ext = tf->a7;
    u64 fid = tf->a6;

    if (ext == SBI_EID_BASE) {
        if (fid == 0ull)
            frame_set_a0_a1(tf, SBI_SUCCESS, SBI_SPEC_VERSION);
        else if (fid == 1ull)
            frame_set_a0_a1(tf, SBI_SUCCESS, SBI_IMPL_ID);
        else if (fid == 2ull)
            frame_set_a0_a1(tf, SBI_SUCCESS, SBI_IMPL_VER);
        else if (fid == 3ull) {
            u64 probe = tf->a0;
            u64 supported = 0ull;
            if (probe == SBI_EID_BASE || probe == SBI_EID_TIME || probe == SBI_LEGACY_CONSOLE_PUTCHAR)
                supported = 1ull;
            frame_set_a0_a1(tf, SBI_SUCCESS, supported);
        } else {
            frame_set_a0_a1(tf, SBI_ERR_NOT_SUPP, 0ull);
        }
        advance_mepc();
        return;
    }

    if (ext == SBI_EID_TIME || ext == SBI_LEGACY_SET_TIMER) {
        sbi_set_timer(tf->a0);
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        advance_mepc();
        return;
    }

    if (ext == SBI_LEGACY_CONSOLE_PUTCHAR) {
        uart_putchar(tf->a0);
        frame_set_a0_a1(tf, SBI_SUCCESS, 0ull);
        advance_mepc();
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

    if (opcode == OP32_OPCODE && (funct3 >= 1u && funct3 <= 3u))
        bounce_to_s_trap(CSR_MCAUSE_ILLEGAL_INSN, (u64)inst);
    else {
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
    u64 addr = frame_get_reg(tf, rs1);
    u64 src = frame_get_reg(tf, rs2);

    if (funct3 == 2u) {
        u32 oldv = mprv_load32(addr);
        u32 newv = oldv;

        if (funct5 == 0x02u) { /* lr.w */
            lr_valid_q = 1ull;
            lr_addr_q = addr;
            frame_set_reg(tf, rd, sext32(oldv));
            advance_mepc();
            return;
        }

        if (funct5 == 0x03u) { /* sc.w */
            if (lr_valid_q && lr_addr_q == addr) {
                mprv_store32(addr, (u32)src);
                frame_set_reg(tf, rd, 0ull);
            } else {
                frame_set_reg(tf, rd, 1ull);
            }
            lr_valid_q = 0ull;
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
        lr_valid_q = 0ull;
        frame_set_reg(tf, rd, sext32(oldv));
        advance_mepc();
        return;
    }

    if (funct3 == 3u) {
        u64 oldv = mprv_load64(addr);
        u64 newv = oldv;

        if (funct5 == 0x02u) { /* lr.d */
            lr_valid_q = 1ull;
            lr_addr_q = addr;
            frame_set_reg(tf, rd, oldv);
            advance_mepc();
            return;
        }

        if (funct5 == 0x03u) { /* sc.d */
            if (lr_valid_q && lr_addr_q == addr) {
                mprv_store64(addr, src);
                frame_set_reg(tf, rd, 0ull);
            } else {
                frame_set_reg(tf, rd, 1ull);
            }
            lr_valid_q = 0ull;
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
        lr_valid_q = 0ull;
        frame_set_reg(tf, rd, oldv);
        advance_mepc();
        return;
    }

    bounce_to_s_trap(CSR_MCAUSE_ILLEGAL_INSN, (u64)inst);
}

void fw_m_trap_dispatch(fw_trap_frame_t *tf) {
    u64 cause = csr_read_mcause();
    u64 tval = csr_read_mtval();
    u64 mstatus = csr_read_mstatus();
    u64 prev_priv = (mstatus & MSTATUS_MPP_MASK) >> MSTATUS_MPP_LSB;
    u32 inst = (u32)tval;
    u32 opcode = inst & 0x7fu;
    u32 funct7 = (inst >> 25) & 0x7fu;

    if (cause == CAUSE_SUPERVISOR_ECALL) {
        handle_sbi_ecall(tf);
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
