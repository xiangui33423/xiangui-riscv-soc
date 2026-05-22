#!/bin/bash
set -euo pipefail

ROOT=software/workload/ucas-cod/benchmark/perf_test/coremark
OUT=$ROOT/rv64im_loop1
CC=${CC:-riscv64-unknown-elf-gcc}
LD=${LD:-riscv64-unknown-elf-ld}
OBJDUMP=${OBJDUMP:-riscv64-unknown-elf-objdump}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}
LIBGCC="$($CC --print-libgcc-file-name -march=rv64im -mabi=lp64)"

CFLAGS=(
  -fno-pic -static -fno-strict-aliasing -fno-builtin -fno-stack-protector
  -ffreestanding -Wall -march=rv64im -mabi=lp64 -O2 -mno-relax -msmall-data-limit=0
  -I software/workload/ucas-cod/benchmark/perf_test/include
  -I software/workload/ucas-cod/benchmark/simple_test/include
  -I $ROOT/../include
  -DCPU_COUNT_PER_US=100 -DTIME -DHAS_PRINTF -DCOREMARK_LOOP=1 -DFLAGS_STR=\"rv64im_loop1\"
)

echo "Building rv64im CoreMark image..."
mkdir -p "$OUT"/{bin,elf,sim,disassembly,obj/core,obj/common,obj/simple_common}

for f in src/main.c src/core_portme.c src/core_main.c src/core_matrix.c src/core_util.c src/core_state.c src/core_list_join.c; do
  base=$(basename "$f" .c)
  "$CC" -c "${CFLAGS[@]}" -o "$OUT/obj/core/$base.o" "$ROOT/$f"
done

"$CC" -c "${CFLAGS[@]}" -o "$OUT/obj/common/start.o" software/workload/ucas-cod/benchmark/perf_test/common/riscv32/start.S
for f in time strcmp strcpy; do
  "$CC" -c "${CFLAGS[@]}" -o "$OUT/obj/common/$f.o" software/workload/ucas-cod/benchmark/perf_test/common/$f.c
done
"$CC" -c "${CFLAGS[@]}" -O0 -o "$OUT/obj/simple_common/perf_cnt.o" software/workload/ucas-cod/benchmark/simple_test/common/perf_cnt.c
"$CC" -c "${CFLAGS[@]}" -O0 -o "$OUT/obj/simple_common/printf.o" software/workload/ucas-cod/benchmark/simple_test/common/printf.c

"$LD" -N -e start -T "$ROOT/user.ld" -m elf64lriscv -o "$OUT/elf/coremark" \
  "$OUT/obj/common/start.o" \
  "$OUT/obj/common/time.o" \
  "$OUT/obj/common/strcmp.o" \
  "$OUT/obj/common/strcpy.o" \
  "$OUT/obj/simple_common/perf_cnt.o" \
  "$OUT/obj/simple_common/printf.o" \
  "$OUT/obj/core/main.o" \
  "$OUT/obj/core/core_portme.o" \
  "$OUT/obj/core/core_main.o" \
  "$OUT/obj/core/core_matrix.o" \
  "$OUT/obj/core/core_util.o" \
  "$OUT/obj/core/core_state.o" \
  "$OUT/obj/core/core_list_join.o" \
  "$LIBGCC"

"$OBJDUMP" -DS "$OUT/elf/coremark" > "$OUT/disassembly/coremark.S"
"$OBJCOPY" -S -O binary \
  -j .text -j .text.* -j .data -j .rodata -j .sdata -j .rodata.* -j .eh_frame \
  -j .bss --set-section-flags .bss=alloc,contents \
  -j .sbss --set-section-flags .sbss=alloc,contents \
  -j .scommon --set-section-flags .scommon=alloc,contents \
  "$OUT/elf/coremark" "$OUT/bin/coremark.bin"
hexdump -v -e '1/1 "%02x\n"' "$OUT/bin/coremark.bin" > "$OUT/sim/coremark.hex"

echo "Compiling perf cached CPU + L2 with rv64im CoreMark..."
iverilog -g2012 -o sim/sim_coremark_cached_perf_l2_im \
  rtl/core/riscv64i_pkg.sv \
  rtl/core/decoder_rv64.sv \
  rtl/core/dual_alu_rv64.sv \
  rtl/core/issue_logic.sv \
  rtl/core/register_file_rv64.sv \
  rtl/core/csr_unit.sv \
  rtl/core/tlb_rv64.sv \
  rtl/core/ptw_rv64.sv \
  rtl/core/lsu_rv64.sv \
  rtl/cache/icache_prefetch.sv \
  rtl/cache/dcache_perf.sv \
  rtl/cache/l2cache.sv \
  rtl/core/rv64_superscalar_6stage.sv \
  rtl/core/rv64_superscalar_6stage_cached_perf.sv \
  rtl/core/rv64_superscalar_6stage_cached_perf_l2.sv \
  testbench/axi_memory_latency.sv \
  sim/tb_coremark_cached_perf_l2_im.sv

echo "Running rv64im CoreMark simulation..."
./sim/sim_coremark_cached_perf_l2_im
