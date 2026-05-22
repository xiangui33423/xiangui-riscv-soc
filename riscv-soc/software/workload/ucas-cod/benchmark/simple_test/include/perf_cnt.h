
#ifndef __PERF_CNT__
#define __PERF_CNT__

#ifdef __cplusplus
extern "C" {
#endif

typedef struct Result {
	int pass;
	unsigned long msec;
	unsigned long inst_cnt;
	unsigned long icache_stall;
	unsigned long dcache_stall;
	unsigned long data_stall;
	unsigned long ctrl_flush;
	unsigned long muldiv_stall;
	unsigned long branch_cnt;
	unsigned long btb_miss;
} Result;

void bench_prepare(Result *res);
void bench_done(Result *res);

#endif
