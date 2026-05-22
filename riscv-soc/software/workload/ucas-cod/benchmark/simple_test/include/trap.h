#ifndef __TRAP_H__
#define __TRAP_H__

__attribute__((noinline))
void _halt(int i) {
    register int a0 asm("a0") = i;
    asm volatile("ebreak" :: "r"(a0));
    for (;;) {}
}

__attribute__((noinline))
void nemu_assert(int cond) {
  if (!cond) {
      _halt(1);
  }
}

__attribute__((noinline))
void hit_good_trap() {
    _halt(0);
}

#endif
