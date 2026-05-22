#include <am.h>
#include <benchmark.h>
#include <trap.h>
#include <limits.h>
#include "perf_cnt.h"

Benchmark *current;
Setting *setting;

static char *start;

#define ARR_SIZE(a) (sizeof((a)) / sizeof((a)[0]))

// The benchmark list

#define ENTRY(_name, _sname, _s1, _s2, _desc) \
  { .prepare = bench_##_name##_prepare, \
    .run = bench_##_name##_run, \
    .validate = bench_##_name##_validate, \
    .name = _sname, \
    .desc = _desc, \
    .settings = {_s1, _s2}, },

Benchmark benchmarks[] = {
  BENCHMARK_LIST(ENTRY)
};

extern char _heap_start[];
extern char _heap_end[];
_Area _heap = {
  .start = _heap_start,
  .end = _heap_end,
};

static const char *bench_check(Benchmark *bench) {
  unsigned long freesp = (unsigned long)_heap.end - (unsigned long)_heap.start;
  if (freesp < setting->mlim) {
    return "(insufficient memory)";
  }
  return NULL;
}

void run_once(Benchmark *b, Result *res) {
  bench_reset();       // reset malloc state
  current->prepare();  // call bechmark's prepare function
  bench_prepare(res);  // clean everything, start timer
  current->run();      // run it
  bench_done(res);     // collect results
  res->pass = current->validate();
}

int main() {
  int pass = 1;

  _Static_assert(ARR_SIZE(benchmarks) > 0, "non benchmark");

  for (int i = 0; i < ARR_SIZE(benchmarks); i ++) {
    Benchmark *bench = &benchmarks[i];
    current = bench;
    setting = &bench->settings[SETTING];
    const char *msg = bench_check(bench);
    printk("[%s] %s: ", bench->name, bench->desc);
    if (msg != NULL) {
      printk("Ignored %s\n", msg);
    } else {
      unsigned long msec = ULONG_MAX;
      unsigned long inst_cnt = 0;
      unsigned long icache_stall = 0;
      unsigned long dcache_stall = 0;
      unsigned long data_stall = 0;
      unsigned long ctrl_flush = 0;
      unsigned long muldiv_stall = 0;
      unsigned long branch_cnt = 0;
      unsigned long btb_miss = 0;
      int succ = 1;
      for (int i = 0; i < REPEAT; i ++) {
        Result res;
        run_once(bench, &res);
        printk(res.pass ? "*" : "X");
        succ &= res.pass;
        if (res.msec < msec) {
          msec         = res.msec;
          inst_cnt     = res.inst_cnt;
          icache_stall = res.icache_stall;
          dcache_stall = res.dcache_stall;
          data_stall   = res.data_stall;
          ctrl_flush   = res.ctrl_flush;
          muldiv_stall = res.muldiv_stall;
          branch_cnt   = res.branch_cnt;
          btb_miss     = res.btb_miss;
        }
      }

      if (succ) printk(" Passed.\n");
      else printk(" Failed.\n");

      pass &= succ;

      // TODO [COD]
      if (msec > 0) {
        printk("  cycles=%lu insts=%lu IPC=%lu.%02lu\n",
          msec, inst_cnt,
          inst_cnt / msec,
          (inst_cnt % msec) * 100 / msec);
        printk("  icache_stall=%lu dcache_stall=%lu data_stall=%lu muldiv_stall=%lu ctrl_flush=%lu\n",
          icache_stall, dcache_stall, data_stall, muldiv_stall, ctrl_flush);
        if (branch_cnt > 0) {
          printk("  btb_branch=%lu btb_miss=%lu btb_acc=%lu%%\n",
            branch_cnt, btb_miss,
            (branch_cnt - btb_miss) * 100 / branch_cnt);
        }

        // Optimization hints
        unsigned long icache_pct  = icache_stall  * 100 / msec;
        unsigned long dcache_pct  = dcache_stall  * 100 / msec;
        unsigned long data_pct    = data_stall     * 100 / msec;
        unsigned long muldiv_pct  = muldiv_stall  * 100 / msec;
        unsigned long ctrl_pct    = ctrl_flush     * 100 / msec;
        unsigned long btb_miss_pct = (branch_cnt > 0) ? btb_miss * 100 / branch_cnt : 0;
        int hint_printed = 0;
        if (icache_pct >= 20) {
          printk("  [hint] ICache stall %lu%% of cycles: try larger ICache or smaller cache line\n", icache_pct);
          hint_printed = 1;
        }
        if (dcache_pct >= 20) {
          printk("  [hint] DCache stall %lu%% of cycles: try larger DCache or improve data locality\n", dcache_pct);
          hint_printed = 1;
        }
        if (data_pct >= 10) {
          printk("  [hint] Data hazard stall %lu%% of cycles: reorder instructions to break RAW chains\n", data_pct);
          hint_printed = 1;
        }
        if (muldiv_pct >= 5) {
          printk("  [hint] MulDiv stall %lu%% of cycles: consider reducing division or using strength reduction\n", muldiv_pct);
          hint_printed = 1;
        }
        if (ctrl_pct >= 10) {
          printk("  [hint] Control flush %lu%% of cycles: branches are frequent, check BTB accuracy below\n", ctrl_pct);
          hint_printed = 1;
        }
        if (btb_miss_pct >= 30) {
          printk("  [hint] BTB miss rate %lu%%: branches are hard to predict, consider loop unrolling or branch elimination\n", btb_miss_pct);
          hint_printed = 1;
        }
        if (!hint_printed) {
          printk("  [hint] No significant bottleneck detected.\n");
        }
      }
    }
  }

  printk("benchmark finished\n");

  if(pass)
	  hit_good_trap();
  else
	  nemu_assert(0);

  return 0;
}

// Library


void* bench_alloc(size_t size) {
  if ((uintptr_t)start % 16 != 0) {
    start = start + 16 - ((uintptr_t)start % 16);
  }
  char *old = start;
  start += size;
  assert((uintptr_t)_heap.start <= (uintptr_t)start && (uintptr_t)start < (uintptr_t)_heap.end);
  for (char *p = old; p != start; p ++) *p = '\0';
  assert((uintptr_t)start - (uintptr_t)_heap.start <= setting->mlim);
  return old;
}

void bench_free(void *ptr) {
}

void bench_reset() {
  start = (char*)_heap.start;
}

static int32_t seed = 1;

void bench_srand(int32_t _seed) {
  seed = _seed & 0x7fff;
}

int32_t bench_rand() {
  seed = (mmul_u(seed , (int32_t)214013L) + (int32_t)2531011L);
  return (seed >> 16) & 0x7fff;
}

// FNV hash
uint32_t checksum(void *start, void *end) {
  const int32_t x = 16777619;
  int32_t hash = 2166136261u;
  for (uint8_t *p = (uint8_t*)start; p + 4 < (uint8_t*)end; p += 4) {
    int32_t h1 = hash;
    for (int i = 0; i < 4; i ++) {
      h1 = mmul_u((h1 ^ p[i]) , x);
    }
    hash = h1;
  }
  hash += hash << 13;
  hash ^= hash >> 7;
  hash += hash << 3;
  hash ^= hash >> 17;
  hash += hash << 5;
  return hash;
}

