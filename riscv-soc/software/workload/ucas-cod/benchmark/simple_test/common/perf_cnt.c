#include "perf_cnt.h"

#define TIMER_ADDR        0x60040000
#define INST_CNT_ADDR     0x60040004
#define ICACHE_STALL_ADDR 0x6004000C
#define DCACHE_STALL_ADDR 0x60040010
#define DATA_STALL_ADDR   0x60040014
#define CTRL_FLUSH_ADDR   0x60040018
#define MULDIV_STALL_ADDR 0x6004001C
#define BRANCH_CNT_ADDR   0x60040020
#define BTB_MISS_ADDR     0x60040024

unsigned long _uptime() {
  volatile unsigned int *counter = (void *)(TIMER_ADDR);
  return *counter;
}

static unsigned long _inst_cnt() {
  volatile unsigned int *counter = (void *)(INST_CNT_ADDR);
  return *counter;
}

static unsigned long _icache_stall() {
  volatile unsigned int *counter = (void *)(ICACHE_STALL_ADDR);
  return *counter;
}

static unsigned long _dcache_stall() {
  volatile unsigned int *counter = (void *)(DCACHE_STALL_ADDR);
  return *counter;
}

static unsigned long _data_stall() {
  volatile unsigned int *counter = (void *)(DATA_STALL_ADDR);
  return *counter;
}

static unsigned long _ctrl_flush() {
  volatile unsigned int *counter = (void *)(CTRL_FLUSH_ADDR);
  return *counter;
}

static unsigned long _muldiv_stall() {
  volatile unsigned int *counter = (void *)(MULDIV_STALL_ADDR);
  return *counter;
}

static unsigned long _branch_cnt() {
  volatile unsigned int *counter = (void *)(BRANCH_CNT_ADDR);
  return *counter;
}

static unsigned long _btb_miss() {
  volatile unsigned int *counter = (void *)(BTB_MISS_ADDR);
  return *counter;
}

void bench_prepare(Result *res) {
  res->msec         = _uptime();
  res->inst_cnt     = _inst_cnt();
  res->icache_stall = _icache_stall();
  res->dcache_stall = _dcache_stall();
  res->data_stall   = _data_stall();
  res->ctrl_flush   = _ctrl_flush();
  res->muldiv_stall = _muldiv_stall();
  res->branch_cnt   = _branch_cnt();
  res->btb_miss     = _btb_miss();
}

void bench_done(Result *res) {
  res->msec         = _uptime()        - res->msec;
  res->inst_cnt     = _inst_cnt()      - res->inst_cnt;
  res->icache_stall = _icache_stall()  - res->icache_stall;
  res->dcache_stall = _dcache_stall()  - res->dcache_stall;
  res->data_stall   = _data_stall()    - res->data_stall;
  res->ctrl_flush   = _ctrl_flush()    - res->ctrl_flush;
  res->muldiv_stall = _muldiv_stall()  - res->muldiv_stall;
  res->branch_cnt   = _branch_cnt()    - res->branch_cnt;
  res->btb_miss     = _btb_miss()      - res->btb_miss;
}
