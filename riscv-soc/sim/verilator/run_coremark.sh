#!/bin/bash
set -e

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
COREMARK_DIR="${REPO_ROOT}/software/workload/ucas-cod/benchmark/perf_test/coremark"
SIM_DIR="${REPO_ROOT}/sim/verilator"
CROSS_COMPILE="${CROSS_COMPILE:-riscv64-unknown-elf-}"
ARCH="riscv32"
COREMARK_MEM="${COREMARK_DIR}/${ARCH}/sim/coremark.mem"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_DIR="${SIM_DIR}/logs/coremark_${TIMESTAMP}"
mkdir -p "${LOG_DIR}"
LOG="${LOG_DIR}/coremark.log"
echo "日志保存在: ${LOG_DIR}"

echo "=== Step 1: 编译 coremark ==="
cd "${COREMARK_DIR}"
make clean ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE}
make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE}

echo "=== Step 2: 生成 .bin 和 .mem ==="
mkdir -p ${ARCH}/bin ${ARCH}/sim
${CROSS_COMPILE}objcopy -S -O binary \
    -j .text -j .text.\* \
    -j .data -j .rodata -j .sdata -j .rodata.\* \
    -j .bss  --set-section-flags .bss=alloc,contents \
    -j .sbss --set-section-flags .sbss=alloc,contents \
    ${ARCH}/elf/coremark ${ARCH}/bin/coremark.bin

xxd -e -c 4 ${ARCH}/bin/coremark.bin \
    | awk -F ":" '{print $2}' \
    | awk -F " " '{print $1}' \
    > "${COREMARK_MEM}"

echo "=== Step 3: 编译仿真器 ==="
cd "${SIM_DIR}"
make clean
make compile

echo "=== Step 4: 运行仿真 ==="
echo "Max cycles: unlimited"
SIM_MAX_CYCLES=0 ./obj_dir/Vtb_riscv32i_cpu "${COREMARK_MEM}" 2>&1 | tee "${LOG}"

if grep -q "hit_good_trap" "${LOG}"; then
    PERF_LINE=$(grep '^\[SIM\] cycles=' "${LOG}" | tail -1)
    CYCLES=$(echo "${PERF_LINE}" | grep -oP 'cycles=\K[0-9]+')
    INSTS=$(echo "${PERF_LINE}"  | grep -oP 'insts=\K[0-9]+')
    IPC=$(echo "${PERF_LINE}"    | grep -oP 'IPC=\K[0-9.]+')
    ICACHE=$(echo "${PERF_LINE}" | grep -oP 'icache_stall=\K[0-9]+')
    DCACHE=$(echo "${PERF_LINE}" | grep -oP 'dcache_stall=\K[0-9]+')
    DSTALL=$(echo "${PERF_LINE}" | grep -oP 'data_stall=\K[0-9]+')
    CFLUSH=$(echo "${PERF_LINE}" | grep -oP 'ctrl_flush=\K[0-9]+')
    echo "[PASS] coremark"
    echo "  cycles=${CYCLES:-?}  insts=${INSTS:-?}  IPC=${IPC:-?}"
    echo "  icache_stall=${ICACHE:-?}  dcache_stall=${DCACHE:-?}  data_stall=${DSTALL:-?}  ctrl_flush=${CFLUSH:-?}"
else
    echo "[FAIL] coremark: 未检测到 hit_good_trap"
fi

echo "=== 完成，日志保存在 ${LOG} ==="
