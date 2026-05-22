typedef unsigned long  u64;
typedef unsigned int   u32;

#define SYS_OPENAT      56
#define SYS_CLOSE       57
#define SYS_WRITE       64
#define SYS_IOCTL       29
#define SYS_EXIT_GROUP  94
#define SYS_MOUNT       40
#define SYS_SCHED_YIELD 124
#define SYS_DUP         23

#define AT_FDCWD       (-100)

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

static long sys_openat(long dfd, const char *path, long flags, long mode)
{
    return sys_call4(SYS_OPENAT, dfd, (long)path, flags, mode);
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

static long sys_mount(const char *src, const char *target, const char *fstype, u64 flags, const void *data)
{
    return sys_call5(SYS_MOUNT, (long)src, (long)target, (long)fstype, (long)flags, (long)data);
}

static long sys_sched_yield(void)
{
    return sys_call0(SYS_SCHED_YIELD);
}

static long sys_dup(long fd)
{
    return sys_call1(SYS_DUP, fd);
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
    sys_call1(SYS_EXIT_GROUP, 1);
    for (;;)
        ;
}

static void setup_console(void)
{
    long fd = sys_openat(AT_FDCWD, "/dev/console", 2, 0);
    if (fd >= 0) {
        (void)sys_dup(fd);
        (void)sys_dup(fd);
    }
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

    run_linux_gpu_demo();
    run_linux_security_demo();

    for (;;)
        (void)sys_sched_yield();
}
