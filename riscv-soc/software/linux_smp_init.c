typedef unsigned long  u64;
typedef unsigned int   u32;
typedef unsigned short u16;
typedef unsigned char  u8;
typedef long           s64;
typedef int            s32;

#define SYS_OPENAT             56
#define SYS_IOCTL              29
#define SYS_CLOSE              57
#define SYS_DUP                23
#define SYS_WRITE              64
#define SYS_EXIT               93
#define SYS_EXIT_GROUP         94
#define SYS_FUTEX              98
#define SYS_MOUNT              40
#define SYS_SCHED_SETAFFINITY  122
#define SYS_SCHED_YIELD        124
#define SYS_GETCPU             168
#define SYS_CLONE              220
#define SYS_WAIT4              260

#define AT_FDCWD              (-100)
#define O_RDWR                2

#define SIGCHLD               17
#define CLONE_VM              0x00000100ul

#define FUTEX_WAIT            0
#define FUTEX_WAKE            1

#define STACK_SIZE            16384
#define SMP_ITERATIONS        16u

static inline long sys_call0(long n)
{
    register long a7 __asm__("a7") = n;
    register long a0 __asm__("a0");
    __asm__ volatile ("ecall" : "=r"(a0) : "r"(a7) : "memory");
    return a0;
}

static inline long sys_call1(long n, long arg0)
{
    register long a7 __asm__("a7") = n;
    register long a0 __asm__("a0") = arg0;
    __asm__ volatile ("ecall" : "+r"(a0) : "r"(a7) : "memory");
    return a0;
}

static inline long sys_call3(long n, long arg0, long arg1, long arg2)
{
    register long a7 __asm__("a7") = n;
    register long a0 __asm__("a0") = arg0;
    register long a1 __asm__("a1") = arg1;
    register long a2 __asm__("a2") = arg2;
    __asm__ volatile ("ecall" : "+r"(a0) : "r"(a1), "r"(a2), "r"(a7) : "memory");
    return a0;
}

static inline long sys_call4(long n, long arg0, long arg1, long arg2, long arg3)
{
    register long a7 __asm__("a7") = n;
    register long a0 __asm__("a0") = arg0;
    register long a1 __asm__("a1") = arg1;
    register long a2 __asm__("a2") = arg2;
    register long a3 __asm__("a3") = arg3;
    __asm__ volatile ("ecall" : "+r"(a0) : "r"(a1), "r"(a2), "r"(a3), "r"(a7) : "memory");
    return a0;
}

static inline long sys_call5(long n, long arg0, long arg1, long arg2, long arg3, long arg4)
{
    register long a7 __asm__("a7") = n;
    register long a0 __asm__("a0") = arg0;
    register long a1 __asm__("a1") = arg1;
    register long a2 __asm__("a2") = arg2;
    register long a3 __asm__("a3") = arg3;
    register long a4 __asm__("a4") = arg4;
    __asm__ volatile ("ecall" : "+r"(a0) : "r"(a1), "r"(a2), "r"(a3), "r"(a4), "r"(a7) : "memory");
    return a0;
}

static inline long sys_call6(long n, long arg0, long arg1, long arg2, long arg3, long arg4, long arg5)
{
    register long a7 __asm__("a7") = n;
    register long a0 __asm__("a0") = arg0;
    register long a1 __asm__("a1") = arg1;
    register long a2 __asm__("a2") = arg2;
    register long a3 __asm__("a3") = arg3;
    register long a4 __asm__("a4") = arg4;
    register long a5 __asm__("a5") = arg5;
    __asm__ volatile ("ecall" : "+r"(a0) : "r"(a1), "r"(a2), "r"(a3), "r"(a4), "r"(a5), "r"(a7) : "memory");
    return a0;
}

static inline void cpu_mb(void)
{
    __asm__ volatile ("fence rw,rw" ::: "memory");
}

static long sys_openat(long dfd, const char *path, long flags, long mode)
{
    return sys_call4(SYS_OPENAT, dfd, (long)path, flags, mode);
}

static long sys_dup(long fd)
{
    return sys_call1(SYS_DUP, fd);
}

static long sys_close(long fd)
{
    return sys_call1(SYS_CLOSE, fd);
}

static long sys_write(long fd, const void *buf, u64 len)
{
    return sys_call3(SYS_WRITE, fd, (long)buf, (long)len);
}

static long sys_ioctl(long fd, long req, long arg)
{
    return sys_call3(SYS_IOCTL, fd, req, arg);
}

static long sys_exit(long code)
{
    return sys_call1(SYS_EXIT, code);
}

static long sys_exit_group(long code)
{
    return sys_call1(SYS_EXIT_GROUP, code);
}

static long sys_futex(volatile u32 *uaddr, long op, u32 val, const void *timeout, volatile u32 *uaddr2, u32 val3)
{
    return sys_call6(SYS_FUTEX, (long)uaddr, op, (long)val, (long)timeout, (long)uaddr2, (long)val3);
}

static long sys_mount(const char *src, const char *target, const char *fstype, u64 flags, const void *data)
{
    return sys_call5(SYS_MOUNT, (long)src, (long)target, (long)fstype, (long)flags, (long)data);
}

static long sys_sched_setaffinity(long pid, u64 cpusetsize, const u64 *mask)
{
    return sys_call3(SYS_SCHED_SETAFFINITY, pid, (long)cpusetsize, (long)mask);
}

static long sys_sched_yield(void)
{
    return sys_call0(SYS_SCHED_YIELD);
}

static long sys_getcpu(u32 *cpu, u32 *node, void *cache)
{
    return sys_call3(SYS_GETCPU, (long)cpu, (long)node, (long)cache);
}

static long sys_clone(unsigned long flags, void *stack, void *parent_tid, unsigned long tls, void *child_tid)
{
    return sys_call5(SYS_CLONE, (long)flags, (long)stack, (long)parent_tid, (long)tls, (long)child_tid);
}

static long sys_wait4(long pid, int *status, int options, void *rusage)
{
    return sys_call4(SYS_WAIT4, pid, (long)status, options, (long)rusage);
}

static int str_len(const char *s)
{
    int n = 0;
    while (s[n] != '\0')
        n++;
    return n;
}

static void write_str(const char *s)
{
    sys_write(1, s, (u64)str_len(s));
}

static void write_ch(char ch)
{
    sys_write(1, &ch, 1);
}

static void write_dec_u32(u32 value)
{
    char buf[16];
    int idx = 0;

    if (value == 0u) {
        write_ch('0');
        return;
    }

    while (value != 0u) {
        buf[idx++] = (char)('0' + (value % 10u));
        value /= 10u;
    }

    while (idx > 0)
        write_ch(buf[--idx]);
}

__attribute__((noreturn))
static void panic_str(const char *msg)
{
    write_str(msg);
    sys_exit_group(1);
    for (;;)
        ;
}

static void setup_console(void)
{
    long fd = sys_openat(AT_FDCWD, "/dev/console", O_RDWR, 0);
    if (fd >= 0) {
        sys_dup(fd);
        sys_dup(fd);
    }
}

enum {
    ST_RESET        = 0,
    ST_CHILD_READY  = 1
};

typedef struct __attribute__((aligned(64))) {
    volatile u32 stage;
    volatile u32 parent_cpu;
    volatile u32 child_cpu;
    volatile u32 iter_seen;
    volatile u64 payload;
    volatile u64 reply;
    volatile u32 child_done;
    volatile u32 reserved0;
} smp_shared_t;

static smp_shared_t shared_state;
static u8 child_stack[STACK_SIZE] __attribute__((aligned(16)));

static void stage_store(u32 value)
{
    cpu_mb();
    shared_state.stage = value;
    cpu_mb();
}

static u32 stage_load(void)
{
    u32 value = shared_state.stage;
    cpu_mb();
    return value;
}

static void futex_wake_stage(void)
{
    (void)sys_futex(&shared_state.stage, FUTEX_WAKE, 1, 0, 0, 0);
}

static void wait_stage_at_least(u32 target)
{
    for (;;) {
        u32 cur = stage_load();
        if (cur >= target)
            return;
        (void)sys_futex(&shared_state.stage, FUTEX_WAIT, cur, 0, 0, 0);
    }
}

static void pin_current_to_cpu(u32 cpu, const char *fail_tag)
{
    u64 mask = 1ull << cpu;
    if (sys_sched_setaffinity(0, sizeof(mask), &mask) < 0)
        panic_str(fail_tag);
}

static u32 current_cpu_or_panic(const char *fail_tag)
{
    u32 cpu = 0xffffffffu;
    if (sys_getcpu(&cpu, 0, 0) < 0)
        panic_str(fail_tag);
    return cpu;
}

static void ensure_running_on_cpu(u32 expect_cpu, const char *fail_tag)
{
    u32 spin;

    for (spin = 0; spin < 100000u; ++spin) {
        if (current_cpu_or_panic(fail_tag) == expect_cpu)
            return;
        (void)sys_sched_yield();
    }

    panic_str(fail_tag);
}

__attribute__((noreturn))
static void child_entry(void)
{
    u32 iter;

    pin_current_to_cpu(1u, "<LINUX-SMP-USER-FAIL-AFF1>\n");
    ensure_running_on_cpu(1u, "<LINUX-SMP-USER-FAIL-CPU1>\n");
    shared_state.child_cpu = current_cpu_or_panic("<LINUX-SMP-USER-FAIL-GETCPU1>\n");
    stage_store(ST_CHILD_READY);
    futex_wake_stage();

    for (iter = 0; iter < SMP_ITERATIONS; ++iter) {
        u64 expect_payload = 0x1122334455667788ull ^ (((u64)iter) << 8);
        u32 expect_stage = 2u + (iter * 2u);
        wait_stage_at_least(expect_stage);
        if (shared_state.payload != expect_payload)
            panic_str("<LINUX-SMP-USER-FAIL-PAYLOAD>\n");
        shared_state.iter_seen = iter;
        cpu_mb();
        shared_state.reply = expect_payload ^ 0x00ff00ff55aa55aaull;
        stage_store(expect_stage + 1u);
        futex_wake_stage();
    }

    shared_state.child_done = 1u;
    stage_store(2u + (SMP_ITERATIONS * 2u));
    futex_wake_stage();
    (void)sys_exit(0);
    for (;;)
        ;
}

static void run_smp_pingpong(void)
{
    long child_pid;
    int wait_status = 0;
    u32 iter;

    pin_current_to_cpu(0u, "<LINUX-SMP-USER-FAIL-AFF0>\n");
    ensure_running_on_cpu(0u, "<LINUX-SMP-USER-FAIL-CPU0>\n");
    shared_state.parent_cpu = current_cpu_or_panic("<LINUX-SMP-USER-FAIL-GETCPU0>\n");

    child_pid = sys_clone(CLONE_VM | SIGCHLD,
                          (void *)(child_stack + STACK_SIZE),
                          0,
                          0,
                          0);
    if (child_pid < 0)
        panic_str("<LINUX-SMP-USER-FAIL-CLONE>\n");
    if (child_pid == 0)
        child_entry();

    wait_stage_at_least(ST_CHILD_READY);
    if (shared_state.child_cpu != 1u)
        panic_str("<LINUX-SMP-USER-FAIL-CHILDCPU>\n");

    for (iter = 0; iter < SMP_ITERATIONS; ++iter) {
        u64 payload = 0x1122334455667788ull ^ (((u64)iter) << 8);
        u64 expect_reply = payload ^ 0x00ff00ff55aa55aaull;
        u32 tx_stage = 2u + (iter * 2u);
        u32 rx_stage = tx_stage + 1u;

        shared_state.payload = payload;
        cpu_mb();
        stage_store(tx_stage);
        futex_wake_stage();
        wait_stage_at_least(rx_stage);
        if (shared_state.iter_seen != iter)
            panic_str("<LINUX-SMP-USER-FAIL-ITER>\n");
        if (shared_state.reply != expect_reply)
            panic_str("<LINUX-SMP-USER-FAIL-REPLY>\n");
    }

    wait_stage_at_least(2u + (SMP_ITERATIONS * 2u));
    if (shared_state.child_done != 1u)
        panic_str("<LINUX-SMP-USER-FAIL-DONE>\n");
    if (sys_wait4(child_pid, &wait_status, 0, 0) < 0)
        panic_str("<LINUX-SMP-USER-FAIL-WAIT4>\n");
    if (wait_status != 0)
        panic_str("<LINUX-SMP-USER-FAIL-STATUS>\n");

    write_str("[ Linux SMP user pingpong OK ] parent_cpu=");
    write_dec_u32(shared_state.parent_cpu);
    write_str(" child_cpu=");
    write_dec_u32(shared_state.child_cpu);
    write_str(" iters=");
    write_dec_u32(SMP_ITERATIONS);
    write_str("\n<LINUX-SMP-USER-OK>\n");
}

#include "linux_gpu_demo.h"
#include "linux_security_demo.h"

int linux_init_main(void)
{
    setup_console();
    write_str("   .-''''-.\n");
    write_str("  /  .--.  \\\n");
    write_str(" /  / __ \\  \\\n");
    write_str(" |  |(oo)|  |\n");
    write_str(" |  | __ |  |\n");
    write_str(" |  \\____/  |\n");
    write_str("  \\  ----  /\n");
    write_str("   '------'\n");
    write_str("[ Shin-chan Linux boot OK ]\n");
    write_str("<LINUX-INIT-OK>\n");

    shared_state.stage = ST_RESET;
    shared_state.parent_cpu = 0xffffffffu;
    shared_state.child_cpu = 0xffffffffu;
    shared_state.iter_seen = 0xffffffffu;
    shared_state.payload = 0ull;
    shared_state.reply = 0ull;
    shared_state.child_done = 0u;

    run_smp_pingpong();
    run_linux_gpu_demo();
    run_linux_security_demo();

    for (;;)
        (void)sys_sched_yield();
}
