#include "machine.h"
#include "time.h"
#include "printf.h"
#include "trap.h"
#include "coremark.h"

#define SIMU 0
#define CPU_FREQ_MHZ 100UL
#define TIMER_INST_CNT_ADDR (TIMER_ADDR + 0x4)

int main(void)
{
    volatile unsigned int *inst_counter = (void *)(TIMER_INST_CNT_ADDR);
    unsigned long start_count = 0;
    unsigned long stop_count = 0;
    unsigned long total_count = 0;
    unsigned long start_inst = 0;
    unsigned long stop_inst = 0;
    unsigned long total_inst = 0;
    unsigned long total_us = 0;
    int err;

    //clear count
    //SOC_TIMER = 0;

    err = 0;
    printf("coremark test begin.\n");

    start_count = get_count();
    start_inst = *inst_counter;

    // Run one coremark test only to avoid repeated "test start" logs.
    if(SIMU) err = core_mark(0, 0, 0x66, COREMARK_LOOP, 7, 1, 2000);
    else     err = core_mark(0, 0, 0x66, COREMARK_LOOP, 7, 1, 2000);

    stop_inst = *inst_counter;
    stop_count     = get_count();
    total_count    = stop_count - start_count;
    total_inst     = stop_inst - start_inst;
    total_us       = div(total_count, CPU_FREQ_MHZ);
    
    if(err == 0)
	    printf("coremark PASS!\n");
    else
	    printf("coremark ERROR!!!\n");

    if (total_count > 0) {
        unsigned int ipc_frac_2dp =
            (unsigned int)(((unsigned long long)(total_inst % total_count) * 100ULL) / total_count);
        printf("coremark: cycles=%u insts=%u IPC=%u.%02u time(us@100MHz)=%u\n",
            (unsigned int)total_count,
            (unsigned int)total_inst,
            (unsigned int)(total_inst / total_count),
            ipc_frac_2dp,
            (unsigned int)total_us);
    } else {
        printf("coremark: cycles=0 insts=%u IPC=0.00 time(us@100MHz)=0\n",
            (unsigned int)total_inst);
    }

    printf("benchmark finished\n");
	
    if(err == 0) hit_good_trap();
    else nemu_assert(0);
    
    return 0;
}
