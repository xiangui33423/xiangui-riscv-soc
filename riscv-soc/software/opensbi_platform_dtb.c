#include "platform/mailbox_regs.h"
#include "platform/plic.h"
#include "platform/shared_scratchpad.h"
#include "platform/types.h"

#define FDT_BEGIN_NODE 1u
#define FDT_END_NODE   2u
#define FDT_PROP       3u
#define FDT_NOP        4u
#define FDT_END        9u

#define CPU_INTC_PHANDLE 1u
#define PLIC_PHANDLE     2u

#define PROBE_MBOX_NODE_FOUND         (1u << 0)
#define PROBE_MBOX_COMPAT_OK          (1u << 1)
#define PROBE_MBOX_REG_OK             (1u << 2)
#define PROBE_MBOX_STATUS_OK          (1u << 3)
#define PROBE_MBOX_CELLS_OK           (1u << 4)
#define PROBE_MBOX_MMIO_OK            (1u << 5)
#define PROBE_SRAM_NODE_FOUND         (1u << 6)
#define PROBE_SRAM_COMPAT_OK          (1u << 7)
#define PROBE_SRAM_REG_OK             (1u << 8)
#define PROBE_SRAM_STATUS_OK          (1u << 9)
#define PROBE_PLIC_NODE_FOUND         (1u << 10)
#define PROBE_PLIC_COMPAT_OK          (1u << 11)
#define PROBE_PLIC_REG_OK             (1u << 12)
#define PROBE_PLIC_STATUS_OK          (1u << 13)
#define PROBE_PLIC_INTC_OK           (1u << 14)
#define PROBE_PLIC_CELLS_OK          (1u << 15)
#define PROBE_PLIC_NDEV_OK           (1u << 16)
#define PROBE_PLIC_IRQ_EXT_OK        (1u << 17)
#define PROBE_PLIC_MMIO_OK           (1u << 18)
#define PROBE_MBOX_INTR_PARENT_OK    (1u << 19)
#define PROBE_MBOX_INTERRUPTS_OK     (1u << 20)

#define PROBE_EXPECTED_MASK ( \
    PROBE_MBOX_NODE_FOUND | PROBE_MBOX_COMPAT_OK | PROBE_MBOX_REG_OK | \
    PROBE_MBOX_STATUS_OK | PROBE_MBOX_CELLS_OK | PROBE_MBOX_MMIO_OK | \
    PROBE_SRAM_NODE_FOUND | PROBE_SRAM_COMPAT_OK | PROBE_SRAM_REG_OK | \
    PROBE_SRAM_STATUS_OK | PROBE_PLIC_NODE_FOUND | PROBE_PLIC_COMPAT_OK | \
    PROBE_PLIC_REG_OK | PROBE_PLIC_STATUS_OK | PROBE_PLIC_INTC_OK | \
    PROBE_PLIC_CELLS_OK | PROBE_PLIC_NDEV_OK | PROBE_PLIC_IRQ_EXT_OK | \
    PROBE_PLIC_MMIO_OK | PROBE_MBOX_INTR_PARENT_OK | PROBE_MBOX_INTERRUPTS_OK)

static u32 dtb_read_be32(const u8 *ptr) {
    return ((u32)ptr[0] << 24) |
           ((u32)ptr[1] << 16) |
           ((u32)ptr[2] << 8) |
           (u32)ptr[3];
}

static u64 dtb_read_be64(const u8 *ptr) {
    return ((u64)dtb_read_be32(ptr) << 32) | (u64)dtb_read_be32(ptr + 4);
}

static const u8 *dtb_align4(const u8 *ptr) {
    while (((unsigned long)ptr & 3ul) != 0ul)
        ++ptr;
    return ptr;
}

static int cstr_is_soc(const char *s) {
    return s[0] == 's' && s[1] == 'o' && s[2] == 'c' && s[3] == '\0';
}

static int cstr_is_mailbox_node(const char *s) {
    return s[0] == 'm' && s[1] == 'a' && s[2] == 'i' && s[3] == 'l' &&
           s[4] == 'b' && s[5] == 'o' && s[6] == 'x' && s[7] == '@' &&
           s[8] == '6' && s[9] == '0' && s[10] == '0' && s[11] == '1' &&
           s[12] == '0' && s[13] == '0' && s[14] == '0' && s[15] == '0' &&
           s[16] == '\0';
}

static int cstr_is_sram_node(const char *s) {
    return s[0] == 's' && s[1] == 'r' && s[2] == 'a' && s[3] == 'm' &&
           s[4] == '@' && s[5] == '6' && s[6] == '0' && s[7] == '0' &&
           s[8] == '3' && s[9] == '0' && s[10] == '0' && s[11] == '0' &&
           s[12] == '0' && s[13] == '\0';
}

static int cstr_is_plic_node(const char *s) {
    return s[0] == 'p' && s[1] == 'l' && s[2] == 'i' && s[3] == 'c' &&
           s[4] == '@' && s[5] == '6' && s[6] == '0' && s[7] == '0' &&
           s[8] == '8' && s[9] == '0' && s[10] == '0' && s[11] == '0' &&
           s[12] == '0' && s[13] == '\0';
}

static int cstr_is_prop_compatible(const char *s) {
    return s[0] == 'c' && s[1] == 'o' && s[2] == 'm' && s[3] == 'p' &&
           s[4] == 'a' && s[5] == 't' && s[6] == 'i' && s[7] == 'b' &&
           s[8] == 'l' && s[9] == 'e' && s[10] == '\0';
}

static int cstr_is_prop_reg(const char *s) {
    return s[0] == 'r' && s[1] == 'e' && s[2] == 'g' && s[3] == '\0';
}

static int cstr_is_prop_status(const char *s) {
    return s[0] == 's' && s[1] == 't' && s[2] == 'a' && s[3] == 't' &&
           s[4] == 'u' && s[5] == 's' && s[6] == '\0';
}

static int cstr_is_prop_mbox_cells(const char *s) {
    return s[0] == '#' && s[1] == 'm' && s[2] == 'b' && s[3] == 'o' &&
           s[4] == 'x' && s[5] == '-' && s[6] == 'c' && s[7] == 'e' &&
           s[8] == 'l' && s[9] == 'l' && s[10] == 's' && s[11] == '\0';
}

static int cstr_is_prop_interrupt_parent(const char *s) {
    return s[0] == 'i' && s[1] == 'n' && s[2] == 't' && s[3] == 'e' &&
           s[4] == 'r' && s[5] == 'r' && s[6] == 'u' && s[7] == 'p' &&
           s[8] == 't' && s[9] == '-' && s[10] == 'p' && s[11] == 'a' &&
           s[12] == 'r' && s[13] == 'e' && s[14] == 'n' && s[15] == 't' &&
           s[16] == '\0';
}

static int cstr_is_prop_interrupts(const char *s) {
    return s[0] == 'i' && s[1] == 'n' && s[2] == 't' && s[3] == 'e' &&
           s[4] == 'r' && s[5] == 'r' && s[6] == 'u' && s[7] == 'p' &&
           s[8] == 't' && s[9] == 's' && s[10] == '\0';
}

static int cstr_is_prop_interrupt_controller(const char *s) {
    return s[0] == 'i' && s[1] == 'n' && s[2] == 't' && s[3] == 'e' &&
           s[4] == 'r' && s[5] == 'r' && s[6] == 'u' && s[7] == 'p' &&
           s[8] == 't' && s[9] == '-' && s[10] == 'c' && s[11] == 'o' &&
           s[12] == 'n' && s[13] == 't' && s[14] == 'r' && s[15] == 'o' &&
           s[16] == 'l' && s[17] == 'l' && s[18] == 'e' && s[19] == 'r' &&
           s[20] == '\0';
}

static int cstr_is_prop_interrupt_cells(const char *s) {
    return s[0] == '#' && s[1] == 'i' && s[2] == 'n' && s[3] == 't' &&
           s[4] == 'e' && s[5] == 'r' && s[6] == 'r' && s[7] == 'u' &&
           s[8] == 'p' && s[9] == 't' && s[10] == '-' && s[11] == 'c' &&
           s[12] == 'e' && s[13] == 'l' && s[14] == 'l' && s[15] == 's' &&
           s[16] == '\0';
}

static int cstr_is_prop_riscv_ndev(const char *s) {
    return s[0] == 'r' && s[1] == 'i' && s[2] == 's' && s[3] == 'c' &&
           s[4] == 'v' && s[5] == ',' && s[6] == 'n' && s[7] == 'd' &&
           s[8] == 'e' && s[9] == 'v' && s[10] == '\0';
}

static int cstr_is_prop_interrupts_extended(const char *s) {
    return s[0] == 'i' && s[1] == 'n' && s[2] == 't' && s[3] == 'e' &&
           s[4] == 'r' && s[5] == 'r' && s[6] == 'u' && s[7] == 'p' &&
           s[8] == 't' && s[9] == 's' && s[10] == '-' && s[11] == 'e' &&
           s[12] == 'x' && s[13] == 't' && s[14] == 'e' && s[15] == 'n' &&
           s[16] == 'd' && s[17] == 'e' && s[18] == 'd' && s[19] == '\0';
}

static int cstr_is_okay(const u8 *value, u32 len) {
    return len >= 5u &&
           value[0] == 'o' &&
           value[1] == 'k' &&
           value[2] == 'a' &&
           value[3] == 'y' &&
           value[4] == '\0';
}

static int cstr_is_mailbox_compat(const u8 *value) {
    return value[0] == 'l' && value[1] == 'i' && value[2] == 'u' &&
           value[3] == 'k' && value[4] == 'e' && value[5] == 'f' &&
           value[6] == 'a' && value[7] == 'n' && value[8] == '2' &&
           value[9] == '4' && value[10] == ',' && value[11] == 'n' &&
           value[12] == 'o' && value[13] == 'c' && value[14] == '-' &&
           value[15] == 'm' && value[16] == 'a' && value[17] == 'i' &&
           value[18] == 'l' && value[19] == 'b' && value[20] == 'o' &&
           value[21] == 'x' && value[22] == '\0';
}

static int cstr_is_sram_compat(const u8 *value) {
    return value[0] == 'l' && value[1] == 'i' && value[2] == 'u' &&
           value[3] == 'k' && value[4] == 'e' && value[5] == 'f' &&
           value[6] == 'a' && value[7] == 'n' && value[8] == '2' &&
           value[9] == '4' && value[10] == ',' && value[11] == 's' &&
           value[12] == 'h' && value[13] == 'a' && value[14] == 'r' &&
           value[15] == 'e' && value[16] == 'd' && value[17] == '-' &&
           value[18] == 's' && value[19] == 'c' && value[20] == 'r' &&
           value[21] == 'a' && value[22] == 't' && value[23] == 'c' &&
           value[24] == 'h' && value[25] == 'p' && value[26] == 'a' &&
           value[27] == 'd' && value[28] == '\0';
}

static int cstr_is_plic_compat(const u8 *value) {
    return value[0] == 's' && value[1] == 'i' && value[2] == 'f' &&
           value[3] == 'i' && value[4] == 'v' && value[5] == 'e' &&
           value[6] == ',' && value[7] == 'p' && value[8] == 'l' &&
           value[9] == 'i' && value[10] == 'c' && value[11] == '-' &&
           value[12] == '1' && value[13] == '.' && value[14] == '0' &&
           value[15] == '.' && value[16] == '0' && value[17] == '\0';
}

static int compat_list_has(const u8 *value, u32 len, u32 kind) {
    u32 off = 0u;

    while (off < len) {
        const u8 *entry = value + off;

        if ((kind == 0u && cstr_is_mailbox_compat(entry)) ||
            (kind == 1u && cstr_is_sram_compat(entry)) ||
            (kind == 2u && cstr_is_plic_compat(entry)))
            return 1;

        while (off < len && value[off] != '\0')
            ++off;
        if (off < len)
            ++off;
    }

    return 0;
}

u32 opensbi_dtb_validate_platform(const void *dtb_ptr) {
    const u8 *dtb = (const u8 *)dtb_ptr;
    const u8 *struct_ptr = dtb + dtb_read_be32(dtb + 8);
    const u8 *strings = dtb + dtb_read_be32(dtb + 12);
    const u8 *struct_end = struct_ptr + dtb_read_be32(dtb + 36);
    u32 bits = 0u;
    u32 depth = 0u;
    int in_soc = 0;
    int current_node = 0;

    while (struct_ptr < struct_end) {
        u32 token = dtb_read_be32(struct_ptr);
        struct_ptr += 4;

        if (token == FDT_BEGIN_NODE) {
            const char *name = (const char *)struct_ptr;

            while (*struct_ptr != '\0')
                ++struct_ptr;
            ++struct_ptr;
            struct_ptr = dtb_align4(struct_ptr);

            ++depth;
            if (depth == 2u && cstr_is_soc(name)) {
                in_soc = 1;
            } else if (in_soc && depth == 3u) {
                if (cstr_is_mailbox_node(name)) {
                    current_node = 1;
                    bits |= PROBE_MBOX_NODE_FOUND;
                } else if (cstr_is_sram_node(name)) {
                    current_node = 2;
                    bits |= PROBE_SRAM_NODE_FOUND;
                } else if (cstr_is_plic_node(name)) {
                    current_node = 3;
                    bits |= PROBE_PLIC_NODE_FOUND;
                } else {
                    current_node = 0;
                }
            }
        } else if (token == FDT_END_NODE) {
            if (depth == 3u)
                current_node = 0;
            if (depth == 2u)
                in_soc = 0;
            if (depth != 0u)
                --depth;
        } else if (token == FDT_PROP) {
            u32 len = dtb_read_be32(struct_ptr);
            u32 nameoff = dtb_read_be32(struct_ptr + 4);
            const u8 *value = struct_ptr + 8;
            const char *prop_name = (const char *)(strings + nameoff);

            struct_ptr = dtb_align4(value + len);

            if (current_node == 1) {
                if (cstr_is_prop_compatible(prop_name) && compat_list_has(value, len, 0u))
                    bits |= PROBE_MBOX_COMPAT_OK;
                else if (cstr_is_prop_reg(prop_name) &&
                         len >= 16u &&
                         dtb_read_be64(value) == MAILBOX_BASE_ADDR &&
                         dtb_read_be64(value + 8) == MAILBOX_REGION_SIZE)
                    bits |= PROBE_MBOX_REG_OK;
                else if (cstr_is_prop_status(prop_name) && cstr_is_okay(value, len))
                    bits |= PROBE_MBOX_STATUS_OK;
                else if (cstr_is_prop_mbox_cells(prop_name) &&
                         len == 4u &&
                         dtb_read_be32(value) == 1u)
                    bits |= PROBE_MBOX_CELLS_OK;
                else if (cstr_is_prop_interrupt_parent(prop_name) &&
                         len == 4u &&
                         dtb_read_be32(value) == PLIC_PHANDLE)
                    bits |= PROBE_MBOX_INTR_PARENT_OK;
                else if (cstr_is_prop_interrupts(prop_name) &&
                         len == 4u &&
                         dtb_read_be32(value) == PLIC_SOURCE_MAILBOX)
                    bits |= PROBE_MBOX_INTERRUPTS_OK;
            } else if (current_node == 2) {
                if (cstr_is_prop_compatible(prop_name) && compat_list_has(value, len, 1u))
                    bits |= PROBE_SRAM_COMPAT_OK;
                else if (cstr_is_prop_reg(prop_name) &&
                         len >= 16u &&
                         dtb_read_be64(value) == SHARED_SCRATCH_BASE_ADDR &&
                         dtb_read_be64(value + 8) == SHARED_SCRATCH_SIZE)
                    bits |= PROBE_SRAM_REG_OK;
                else if (cstr_is_prop_status(prop_name) && cstr_is_okay(value, len))
                    bits |= PROBE_SRAM_STATUS_OK;
            } else if (current_node == 3) {
                if (cstr_is_prop_compatible(prop_name) && compat_list_has(value, len, 2u))
                    bits |= PROBE_PLIC_COMPAT_OK;
                else if (cstr_is_prop_reg(prop_name) &&
                         len >= 16u &&
                         dtb_read_be64(value) == PLIC_BASE_ADDR &&
                         dtb_read_be64(value + 8) == PLIC_REGION_SIZE)
                    bits |= PROBE_PLIC_REG_OK;
                else if (cstr_is_prop_status(prop_name) && cstr_is_okay(value, len))
                    bits |= PROBE_PLIC_STATUS_OK;
                else if (cstr_is_prop_interrupt_controller(prop_name) && len == 0u)
                    bits |= PROBE_PLIC_INTC_OK;
                else if (cstr_is_prop_interrupt_cells(prop_name) &&
                         len == 4u &&
                         dtb_read_be32(value) == 1u)
                    bits |= PROBE_PLIC_CELLS_OK;
                else if (cstr_is_prop_riscv_ndev(prop_name) &&
                         len == 4u &&
                         dtb_read_be32(value) == 1u)
                    bits |= PROBE_PLIC_NDEV_OK;
                else if (cstr_is_prop_interrupts_extended(prop_name) &&
                         len == 16u &&
                         dtb_read_be32(value + 0) == CPU_INTC_PHANDLE &&
                         dtb_read_be32(value + 4) == 11u &&
                         dtb_read_be32(value + 8) == CPU_INTC_PHANDLE &&
                         dtb_read_be32(value + 12) == 9u)
                    bits |= PROBE_PLIC_IRQ_EXT_OK;
            }
        } else if (token == FDT_NOP) {
        } else if (token == FDT_END) {
            break;
        } else {
            break;
        }
    }

    if ((bits & (PROBE_MBOX_NODE_FOUND |
                 PROBE_MBOX_COMPAT_OK |
                 PROBE_MBOX_REG_OK |
                 PROBE_MBOX_STATUS_OK |
                 PROBE_MBOX_CELLS_OK)) ==
        (PROBE_MBOX_NODE_FOUND |
         PROBE_MBOX_COMPAT_OK |
         PROBE_MBOX_REG_OK |
         PROBE_MBOX_STATUS_OK |
         PROBE_MBOX_CELLS_OK)) {
        u32 status = mailbox_reg_read(MAILBOX_REG_STATUS);
        if ((status & MAILBOX_STATUS_TX_READY) != 0u &&
            (status & (MAILBOX_STATUS_RX_VALID |
                       MAILBOX_STATUS_RX_OVERFLOW |
                       MAILBOX_STATUS_IRQ)) == 0u)
            bits |= PROBE_MBOX_MMIO_OK;
    }

    if ((bits & (PROBE_PLIC_NODE_FOUND |
                 PROBE_PLIC_COMPAT_OK |
                 PROBE_PLIC_REG_OK |
                 PROBE_PLIC_STATUS_OK |
                 PROBE_PLIC_INTC_OK |
                 PROBE_PLIC_CELLS_OK |
                 PROBE_PLIC_NDEV_OK |
                 PROBE_PLIC_IRQ_EXT_OK)) ==
        (PROBE_PLIC_NODE_FOUND |
         PROBE_PLIC_COMPAT_OK |
         PROBE_PLIC_REG_OK |
         PROBE_PLIC_STATUS_OK |
         PROBE_PLIC_INTC_OK |
         PROBE_PLIC_CELLS_OK |
         PROBE_PLIC_NDEV_OK |
         PROBE_PLIC_IRQ_EXT_OK)) {
        u32 saved_priority = plic_reg_read(PLIC_PRIORITY1_OFF);
        u32 saved_enable_m = plic_reg_read(PLIC_ENABLE_M_OFF);
        u32 saved_enable_s = plic_reg_read(PLIC_ENABLE_S_OFF);
        u32 saved_thresh_m = plic_reg_read(PLIC_THRESHOLD_M_OFF);
        u32 saved_thresh_s = plic_reg_read(PLIC_THRESHOLD_S_OFF);

        plic_reg_write(PLIC_ENABLE_M_OFF, 0u);
        plic_reg_write(PLIC_ENABLE_S_OFF, 0u);
        plic_reg_write(PLIC_THRESHOLD_M_OFF, 0u);
        plic_reg_write(PLIC_THRESHOLD_S_OFF, 0u);
        plic_reg_write(PLIC_PRIORITY1_OFF, 1u);

        if ((plic_reg_read(PLIC_PRIORITY1_OFF) & 7u) == 1u &&
            (plic_reg_read(PLIC_PENDING_OFF) & (1u << PLIC_SOURCE_MAILBOX)) == 0u &&
            plic_reg_read(PLIC_CLAIM_M_OFF) == 0u &&
            plic_reg_read(PLIC_CLAIM_S_OFF) == 0u)
            bits |= PROBE_PLIC_MMIO_OK;

        plic_reg_write(PLIC_PRIORITY1_OFF, saved_priority);
        plic_reg_write(PLIC_ENABLE_M_OFF, saved_enable_m);
        plic_reg_write(PLIC_ENABLE_S_OFF, saved_enable_s);
        plic_reg_write(PLIC_THRESHOLD_M_OFF, saved_thresh_m);
        plic_reg_write(PLIC_THRESHOLD_S_OFF, saved_thresh_s);
    }

    return PROBE_EXPECTED_MASK ^ bits;
}
