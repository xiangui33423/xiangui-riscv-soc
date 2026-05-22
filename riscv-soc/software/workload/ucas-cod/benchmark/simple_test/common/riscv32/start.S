.globl global_result
.globl start 
.type start, @function

start:
#ifdef MICROBENCH
  # Keep stack in high memory region above heap_end (0x02000000).
  li sp, 0x03fffff0
#else
  li sp, 0x4000
#endif
  j continued 
  nop

global_result:
  .word 0xffffffff

continued:
  jal main
  jal hit_good_trap

