#ifndef LINUX_GPU_DEMO_H
#define LINUX_GPU_DEMO_H

#include "../third_party/linux_boot/src/linux-6.6.129/include/uapi/linux/xiangui_gpu.h"

#define GPU_DEV_PATH            "/dev/" XIANGUI_GPU_DEVICE_NAME

#ifndef O_RDWR
#define O_RDWR                  2
#endif

#define SYS_MMAP                222
#define SYS_PPOLL               73

#define PROT_READ               0x1
#define PROT_WRITE              0x2
#define MAP_SHARED              0x01

#define POLLIN                  0x0001
#define POLLOUT                 0x0004
#define GPU_DEMO_PAGE_SHIFT     12
#define GPU_OP_LOADGL           0x14u
#define GPU_OP_STOREGL          0x15u

struct gpu_demo_pollfd {
    int fd;
    short events;
    short revents;
};

struct gpu_demo_timespec {
    long long tv_sec;
    long long tv_nsec;
};

static inline void gpu_demo_mb(void)
{
    __asm__ volatile ("fence rw,rw" ::: "memory");
}

static u32 gpu_inst_i(u32 op, u32 rd, u32 rs1, u32 imm16)
{
    return ((op & 0x3fu) << 26) |
           ((rd & 0x1fu) << 21) |
           ((rs1 & 0x1fu) << 16) |
           (imm16 & 0xffffu);
}

static u32 gpu_inst_store(u32 op, u32 rs1, u32 rs2, u32 imm11)
{
    return ((op & 0x3fu) << 26) |
           ((rs1 & 0x1fu) << 16) |
           ((rs2 & 0x1fu) << 11) |
           (imm11 & 0x7ffu);
}

static void write_hex_u32(u32 value)
{
    int shift;
    for (shift = 28; shift >= 0; shift -= 4) {
        u32 digit = (value >> (u32)shift) & 0xfu;
        write_ch((char)(digit < 10u ? ('0' + digit) : ('a' + (digit - 10u))));
    }
}

static void gpu_read_snapshot_or_panic(long fd, struct xiangui_gpu_snapshot *snap, const char *fail_tag)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_GET_INFO, (long)snap);
    if (rc != 0)
        panic_str(fail_tag);
}

static void gpu_write_cmd_or_panic(long fd, u32 cmd, u32 data, const char *fail_tag)
{
    struct xiangui_gpu_cmd_packet pkt;
    long rc;

    pkt.cmd = cmd;
    pkt.data = data;
    rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_SUBMIT_CMD, (long)&pkt);
    if (rc != 0)
        panic_str(fail_tag);
}

static void gpu_wait_idle_or_panic(long fd, struct xiangui_gpu_snapshot *snap)
{
    struct xiangui_gpu_wait_idle req;
    long rc;

    req.timeout_iters = XIANGUI_GPU_WAIT_TIMEOUT_DEFAULT;
    req.reserved = 0u;
    req.snapshot.id = 0u;
    req.snapshot.status = 0u;
    req.snapshot.launches = 0u;
    req.snapshot.raw_status = 0u;

    rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_WAIT_IDLE, (long)&req);
    if (rc != 0)
        panic_str("<LINUX-GPU-FAIL-TIMEOUT>\n");

    *snap = req.snapshot;
}

static void gpu_reset_or_panic(long fd, struct xiangui_gpu_snapshot *snap, const char *fail_tag)
{
    struct xiangui_gpu_reset req;
    long rc;

    req.flags = XIANGUI_GPU_RESET_FLAGS_NONE;
    req.reserved = 0u;
    req.snapshot.id = 0u;
    req.snapshot.status = 0u;
    req.snapshot.launches = 0u;
    req.snapshot.raw_status = 0u;

    rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_RESET, (long)&req);
    if (rc != 0)
        panic_str(fail_tag);

    *snap = req.snapshot;
}

static u32 gpu_shared_read32_or_panic(long fd, u32 offset, const char *fail_tag)
{
    struct xiangui_gpu_shared_word req;
    long rc;

    req.offset = offset;
    req.value = 0u;
    rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_SHARED_READ32, (long)&req);
    if (rc != 0)
        panic_str(fail_tag);

    return req.value;
}

static void gpu_dma_copy_or_panic(long fd, u32 src_offset, u32 dst_offset, u32 words,
                                  struct xiangui_gpu_snapshot *snap, const char *fail_tag)
{
    struct xiangui_gpu_dma_copy req;
    long rc;

    req.src_offset = src_offset;
    req.dst_offset = dst_offset;
    req.words = words;
    req.reserved = 0u;
    req.snapshot.id = 0u;
    req.snapshot.status = 0u;
    req.snapshot.launches = 0u;
    req.snapshot.raw_status = 0u;

    rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_DMA_COPY, (long)&req);
    if (rc != 0)
        panic_str(fail_tag);

    *snap = req.snapshot;
}

static void gpu_get_shared_info_or_panic(long fd, struct xiangui_gpu_shared_info *info,
                                         const char *fail_tag)
{
    long rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_GET_SHARED_INFO, (long)info);
    if (rc != 0)
        panic_str(fail_tag);
}

static void gpu_sync_range_or_panic(long fd, u32 offset, u32 length, u32 flags,
                                    const char *fail_tag)
{
    struct xiangui_gpu_sync_range req;
    long rc;

    req.offset = offset;
    req.length = length;
    req.flags = flags;
    req.reserved = 0u;

    rc = sys_ioctl(fd, (long)XIANGUI_GPU_IOCTL_SYNC_RANGE, (long)&req);
    if (rc != 0)
        panic_str(fail_tag);
}

static volatile u32 *gpu_mmap_shared_or_panic(long fd, u32 window_size, u32 mmap_pgoff,
                                              const char *fail_tag)
{
    u64 mmap_offset = ((u64)mmap_pgoff) << GPU_DEMO_PAGE_SHIFT;
    long rc = sys_call6(SYS_MMAP, 0, (long)window_size,
                        PROT_READ | PROT_WRITE, MAP_SHARED,
                        fd, (long)mmap_offset);
    if (rc < 0)
        panic_str(fail_tag);
    return (volatile u32 *)rc;
}

static void gpu_poll_idle_or_panic(long fd, const char *fail_tag)
{
    struct gpu_demo_pollfd pfd;
    struct gpu_demo_timespec ts;
    long rc;

    pfd.fd = (int)fd;
    pfd.events = POLLIN | POLLOUT;
    pfd.revents = 0;
    ts.tv_sec = 0;
    ts.tv_nsec = 0;

    rc = sys_call5(SYS_PPOLL, (long)&pfd, 1, (long)&ts, 0, 0);
    if (rc < 0)
        panic_str(fail_tag);
    if (rc == 0 || (pfd.revents & POLLOUT) == 0)
        panic_str(fail_tag);
}

static void gpu_uniform_write_reg_or_panic(long fd, u32 reg_idx, u32 value,
                                           const char *fail_tag)
{
    gpu_write_cmd_or_panic(fd, XIANGUI_GPU_CMD_SET_ARGS, value, fail_tag);
    gpu_write_cmd_or_panic(fd, XIANGUI_GPU_CMD_WRITE_REG, reg_idx & 0x1fu, fail_tag);
}

static void mount_devtmpfs_or_panic(void)
{
    long rc = sys_mount("devtmpfs", "/dev", "devtmpfs", 0, 0);
    if (rc != 0 && rc != -16)
        panic_str("<LINUX-GPU-FAIL-DEVMOUNT>\n");
}

static void run_linux_gpu_demo(void)
{
    long gpu_fd;
    struct xiangui_gpu_snapshot before;
    struct xiangui_gpu_snapshot after_reset;
    struct xiangui_gpu_snapshot after;
    struct xiangui_gpu_snapshot after_dma;
    struct xiangui_gpu_snapshot after_isa;
    struct xiangui_gpu_shared_info shared_info;
    volatile u32 *shared_words;
    u32 coherent_pattern = 0x13579bdfu;
    u32 coherent_dst_offset = 0x40u;
    u32 isa_pattern = 0x2468ace0u;
    u32 isa_src_offset = 0x80u;
    u32 isa_dst_offset = 0xc0u;
    u32 coherent_value;
    u32 isa_value;

    mount_devtmpfs_or_panic();

    gpu_fd = sys_openat(AT_FDCWD, GPU_DEV_PATH, O_RDWR, 0);
    if (gpu_fd < 0)
        panic_str("<LINUX-GPU-FAIL-DEVOPEN>\n");

    gpu_read_snapshot_or_panic(gpu_fd, &before, "<LINUX-GPU-FAIL-READ0>\n");
    if (before.id != XIANGUI_GPU_MMIO_ID)
        panic_str("<LINUX-GPU-FAIL-BADID>\n");

    gpu_get_shared_info_or_panic(gpu_fd, &shared_info, "<LINUX-GPU-FAIL-SHINFO>\n");
    if (shared_info.window_size != XIANGUI_GPU_COHERENT_WINDOW_SIZE)
        panic_str("<LINUX-GPU-FAIL-SHSIZE>\n");
    if (shared_info.mmap_pgoff != XIANGUI_GPU_MMAP_SHARED_PGOFF)
        panic_str("<LINUX-GPU-FAIL-SHPGOFF>\n");
    shared_words = gpu_mmap_shared_or_panic(gpu_fd, shared_info.window_size,
                                            shared_info.mmap_pgoff,
                                            "<LINUX-GPU-FAIL-MMAP>\n");

    gpu_reset_or_panic(gpu_fd, &after_reset, "<LINUX-GPU-FAIL-RESET>\n");
    if (after_reset.id != XIANGUI_GPU_MMIO_ID)
        panic_str("<LINUX-GPU-FAIL-BADID-RESET>\n");
    if ((after_reset.status & XIANGUI_GPU_STATUS_IDLE) == 0u)
        panic_str("<LINUX-GPU-FAIL-NOT-IDLE-RESET>\n");
    gpu_poll_idle_or_panic(gpu_fd, "<LINUX-GPU-FAIL-POLL0>\n");

    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LOAD_PROG, 1u, "<LINUX-GPU-FAIL-WRITE0>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LOAD_PROG, XIANGUI_GPU_INST_HALT, "<LINUX-GPU-FAIL-WRITE1>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LAUNCH, 0u, "<LINUX-GPU-FAIL-WRITE2>\n");
    gpu_wait_idle_or_panic(gpu_fd, &after);
    gpu_read_snapshot_or_panic(gpu_fd, &after, "<LINUX-GPU-FAIL-READ1>\n");
    if (after.launches != (after_reset.launches + 1u))
        panic_str("<LINUX-GPU-FAIL-LAUNCHCNT>\n");
    gpu_poll_idle_or_panic(gpu_fd, "<LINUX-GPU-FAIL-POLL1>\n");

    shared_words[0] = coherent_pattern;
    shared_words[coherent_dst_offset / 4u] = 0u;
    gpu_demo_mb();
    gpu_sync_range_or_panic(gpu_fd, 0u, coherent_dst_offset + 4u,
                            XIANGUI_GPU_SYNC_TO_DEVICE,
                            "<LINUX-GPU-FAIL-SYNC0>\n");
    if (gpu_shared_read32_or_panic(gpu_fd, 0u, "<LINUX-GPU-FAIL-SHREADSRC>\n") != coherent_pattern)
        panic_str("<LINUX-GPU-FAIL-SHSRCBAD>\n");
    gpu_dma_copy_or_panic(gpu_fd, 0u, coherent_dst_offset, 1u, &after_dma, "<LINUX-GPU-FAIL-DMACOPY>\n");
    gpu_sync_range_or_panic(gpu_fd, coherent_dst_offset, 4u,
                            XIANGUI_GPU_SYNC_FROM_DEVICE,
                            "<LINUX-GPU-FAIL-SYNC1>\n");
    gpu_demo_mb();
    coherent_value = shared_words[coherent_dst_offset / 4u];
    if (coherent_value != coherent_pattern)
        panic_str("<LINUX-GPU-FAIL-COHERENT>\n");
    gpu_poll_idle_or_panic(gpu_fd, "<LINUX-GPU-FAIL-POLL2>\n");

    shared_words[isa_src_offset / 4u] = isa_pattern;
    shared_words[isa_dst_offset / 4u] = 0u;
    gpu_demo_mb();
    gpu_sync_range_or_panic(gpu_fd, isa_src_offset, 4u,
                            XIANGUI_GPU_SYNC_TO_DEVICE,
                            "<LINUX-GPU-FAIL-SYNC2>\n");
    gpu_sync_range_or_panic(gpu_fd, isa_dst_offset, 4u,
                            XIANGUI_GPU_SYNC_TO_DEVICE,
                            "<LINUX-GPU-FAIL-SYNC3>\n");
    gpu_reset_or_panic(gpu_fd, &after_reset, "<LINUX-GPU-FAIL-RESET2>\n");
    gpu_uniform_write_reg_or_panic(gpu_fd, 1u, (u32)XIANGUI_GPU_COHERENT_GPU_BASE,
                                   "<LINUX-GPU-FAIL-SETREG>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LOAD_PROG, 3u, "<LINUX-GPU-FAIL-ISA-WRITE0>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LOAD_PROG,
                           gpu_inst_i(GPU_OP_LOADGL, 3u, 1u, isa_src_offset),
                           "<LINUX-GPU-FAIL-ISA-WRITE1>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LOAD_PROG,
                           gpu_inst_store(GPU_OP_STOREGL, 1u, 3u, isa_dst_offset),
                           "<LINUX-GPU-FAIL-ISA-WRITE2>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LOAD_PROG,
                           XIANGUI_GPU_INST_HALT,
                           "<LINUX-GPU-FAIL-ISA-WRITE3>\n");
    gpu_write_cmd_or_panic(gpu_fd, XIANGUI_GPU_CMD_LAUNCH, 0u, "<LINUX-GPU-FAIL-ISA-LAUNCH>\n");
    gpu_wait_idle_or_panic(gpu_fd, &after_isa);
    gpu_sync_range_or_panic(gpu_fd, isa_dst_offset, 4u,
                            XIANGUI_GPU_SYNC_FROM_DEVICE,
                            "<LINUX-GPU-FAIL-SYNC4>\n");
    gpu_demo_mb();
    isa_value = shared_words[isa_dst_offset / 4u];
    if (isa_value != isa_pattern)
        panic_str("<LINUX-GPU-FAIL-ISA-COHERENT>\n");
    gpu_poll_idle_or_panic(gpu_fd, "<LINUX-GPU-FAIL-POLL3>\n");

    (void)sys_close(gpu_fd);

    write_str("[ Linux opened GPU driver ] node=");
    write_str(GPU_DEV_PATH);
    write_str("\n[ Linux GPU demo OK ] id=0x");
    write_hex_u32(after.id);
    write_str(" launches=");
    write_dec_u32(after.launches);
    write_str(" raw=0x");
    write_hex_u32(after.raw_status);
    write_str("\n[ Linux GPU mmap/shared info OK ] bytes=");
    write_dec_u32(shared_info.window_size);
    write_str(" pgoff=");
    write_dec_u32(shared_info.mmap_pgoff);
    write_str("\n[ Linux GPU coherent copy OK ] pattern=0x");
    write_hex_u32(coherent_value);
    write_str(" dma_raw=0x");
    write_hex_u32(after_dma.raw_status);
    write_str(" words=1\n[ Linux GPU ISA coherent load/store OK ] pattern=0x");
    write_hex_u32(isa_value);
    write_str(" raw=0x");
    write_hex_u32(after_isa.raw_status);
    write_str("\n<LINUX-GPU-ISA-COH-OK>\n<LINUX-GPU-COH-OK>\n<LINUX-GPU-OK>\n");
}

#endif
