#ifndef LINUX_SECURITY_DEMO_H
#define LINUX_SECURITY_DEMO_H

#include "../third_party/linux_boot/src/linux-6.6.129/include/uapi/linux/xiangui_security.h"

#define SECURITY_DEV_PATH                "/dev/" XIANGUI_SECURITY_DEVICE_NAME
#define SECURITY_DEMO_REGION_INDEX       3u
#define SECURITY_CPU_POLL_ITERS          1024u

#ifndef O_RDWR
#define O_RDWR                           2
#endif

static void security_write_hex_u32(u32 value)
{
    int shift;
    for (shift = 28; shift >= 0; shift -= 4) {
        u32 digit = (value >> (u32)shift) & 0xfu;
        write_ch((char)(digit < 10u ? ('0' + digit) : ('a' + (digit - 10u))));
    }
}

static void security_mount_devtmpfs_or_panic(void)
{
    long rc = sys_mount("devtmpfs", "/dev", "devtmpfs", 0, 0);
    if (rc != 0 && rc != -16)
        panic_str("<LINUX-SECURITY-FAIL-DEVMOUNT>\n");
}

static void security_get_info_or_panic(long fd, struct xiangui_security_info *info)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_SECURITY_IOCTL_GET_INFO, (long)info);
    if (rc != 0)
        panic_str("<LINUX-SECURITY-FAIL-GETINFO>\n");
}

static void security_get_region_or_panic(long fd, struct xiangui_security_region *region,
                                         const char *fail_tag)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_SECURITY_IOCTL_GET_REGION, (long)region);
    if (rc != 0)
        panic_str(fail_tag);
}

static void security_get_cpu_info_or_panic(long fd, struct xiangui_security_cpu_info *info)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_SECURITY_IOCTL_GET_CPU_INFO, (long)info);
    if (rc != 0)
        panic_str("<LINUX-SECURITY-FAIL-CPUINFO>\n");
}

static void security_get_cpu_state_or_panic(long fd, struct xiangui_security_cpu_state *state,
                                            const char *fail_tag)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_SECURITY_IOCTL_GET_CPU_STATE, (long)state);
    if (rc != 0)
        panic_str(fail_tag);
}

static void security_set_cpu_ctrl_or_panic(long fd, struct xiangui_security_cpu_ctrl *ctrl,
                                           const char *fail_tag)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_SECURITY_IOCTL_SET_CPU_CTRL, (long)ctrl);
    if (rc != 0)
        panic_str(fail_tag);
}

static void security_poll_cpu_state(long fd, struct xiangui_security_cpu_state *state)
{
    u32 iter;

    for (iter = 0u; iter < SECURITY_CPU_POLL_ITERS; ++iter) {
        security_get_cpu_state_or_panic(fd, state, "<LINUX-SECURITY-FAIL-CPUSTATE>\n");
        if ((state->status & XIANGUI_SECURITY_CPU_STATUS_PRESENT) != 0u &&
            (state->status & XIANGUI_SECURITY_CPU_STATUS_ENABLED) != 0u &&
            state->heartbeat != 0u &&
            state->scan_count != 0u)
            return;
    }
}

static void run_linux_security_demo(void)
{
    long sec_fd;
    struct xiangui_security_info info;
    struct xiangui_security_region region0;
    struct xiangui_security_region region3;
    struct xiangui_security_cpu_info cpu_info;
    struct xiangui_security_cpu_ctrl cpu_ctrl;
    struct xiangui_security_cpu_state cpu_state;

    security_mount_devtmpfs_or_panic();

    sec_fd = sys_openat(AT_FDCWD, SECURITY_DEV_PATH, O_RDWR, 0);
    if (sec_fd < 0)
        panic_str("<LINUX-SECURITY-FAIL-DEVOPEN>\n");

    info.num_regions = 0u;
    info.region_stride = 0u;
    info.reserved0 = 0u;
    info.reserved1 = 0u;
    security_get_info_or_panic(sec_fd, &info);
    if (info.num_regions <= SECURITY_DEMO_REGION_INDEX)
        panic_str("<LINUX-SECURITY-FAIL-NREGIONS>\n");

    region0.index = 0u;
    region0.reserved0 = 0u;
    region0.base = 0u;
    region0.mask = 0u;
    region0.cfg = 0u;
    region0.reserved1 = 0u;
    security_get_region_or_panic(sec_fd, &region0, "<LINUX-SECURITY-FAIL-READ0>\n");

    region3.index = SECURITY_DEMO_REGION_INDEX;
    region3.reserved0 = 0u;
    region3.base = 0u;
    region3.mask = 0u;
    region3.cfg = 0u;
    region3.reserved1 = 0u;
    security_get_region_or_panic(sec_fd, &region3, "<LINUX-SECURITY-FAIL-READ3>\n");

    cpu_info.id = 0u;
    cpu_info.ctrl_offset = 0u;
    cpu_info.status_offset = 0u;
    cpu_info.reserved0 = 0u;
    security_get_cpu_info_or_panic(sec_fd, &cpu_info);
    if (cpu_info.id != XIANGUI_SECURITY_CPU_ID_VALUE)
        panic_str("<LINUX-SECURITY-FAIL-CPUID>\n");

    cpu_state.ctrl = 0u;
    cpu_state.status = 0u;
    cpu_state.pc = 0u;
    cpu_state.heartbeat = 0u;
    cpu_state.scan_count = 0u;
    cpu_state.last_region0_base = 0u;
    cpu_state.last_region0_cfg = 0u;
    cpu_state.last_region3_base = 0u;
    cpu_state.last_region3_cfg = 0u;
    security_get_cpu_state_or_panic(sec_fd, &cpu_state, "<LINUX-SECURITY-FAIL-CPUSTATE0>\n");

    if ((cpu_state.status & XIANGUI_SECURITY_CPU_STATUS_ENABLED) == 0u) {
        cpu_ctrl.ctrl = XIANGUI_SECURITY_CPU_CTRL_ENABLE;
        cpu_ctrl.reserved0 = 0u;
        cpu_ctrl.reserved1 = 0u;
        cpu_ctrl.reserved2 = 0u;
        security_set_cpu_ctrl_or_panic(sec_fd, &cpu_ctrl, "<LINUX-SECURITY-FAIL-CPUCTRL>\n");
    }

    security_poll_cpu_state(sec_fd, &cpu_state);
    if ((cpu_state.status & XIANGUI_SECURITY_CPU_STATUS_ENABLED) == 0u)
        panic_str("<LINUX-SECURITY-FAIL-CPUENABLE>\n");

    (void)sys_close(sec_fd);

    write_str("[ Linux opened security driver ] node=");
    write_str(SECURITY_DEV_PATH);
    write_str("\n[ Linux security driver OK ] regions=");
    write_dec_u32(info.num_regions);
    write_str(" region0_cfg=0x");
    security_write_hex_u32(region0.cfg);
    write_str(" region3_base=0x");
    security_write_hex_u32(region3.base);
    write_str(" region3_mask=0x");
    security_write_hex_u32(region3.mask);
    write_str(" region3_cfg=0x");
    security_write_hex_u32(region3.cfg);
    write_str(" cpu_status=0x");
    security_write_hex_u32(cpu_state.status);
    write_str(" cpu_ctrl=0x");
    security_write_hex_u32(cpu_state.ctrl);
    write_str(" cpu_pc=0x");
    security_write_hex_u32(cpu_state.pc);
    write_str(" cpu_hb=0x");
    security_write_hex_u32(cpu_state.heartbeat);
    write_str(" cpu_scan=0x");
    security_write_hex_u32(cpu_state.scan_count);
    write_str("\n<LINUX-SECURITY-OK>\n");
}

#endif
