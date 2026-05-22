#!/bin/bash
# compare_cache_ipc.sh
# 分别用有 cache / 无 cache 编译并运行所有 microbench，对比 IPC
# 用法: ./compare_cache_ipc.sh [HIT_LATENCY] [MISS_LATENCY]
#   HIT_LATENCY  默认 10 (DDR3 row-hit  ~10ns @1GHz)
#   MISS_LATENCY 默认 40 (DDR3 row-miss ~40ns @1GHz)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MEM_DIR="${SCRIPT_DIR}/../../software/workload/ucas-cod/benchmark/simple_test/microbench/riscv32/sim"

HIT=${1:-10}
MISS=${2:-40}
WORKLOADS="fib qsort sieve queen md5 bf ssort dinic 15pz"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_DIR="${SCRIPT_DIR}/logs/cache_compare_${TIMESTAMP}"
mkdir -p "${LOG_DIR}"

FILL_CYCLES=$((MISS + 3 * HIT))
echo "日志目录: ${LOG_DIR}"
echo "内存延迟: HIT=${HIT} 周期, MISS=${MISS} 周期"
echo "  (32B cacheline 填充: ${FILL_CYCLES} 周期 = ${MISS}+3×${HIT})"

cd "${SCRIPT_DIR}"

# ---------- 第一轮：有 Cache ----------
echo ""
echo "===== [1/2] 编译 (有 Cache: ICACHE=1 DCACHE=1) ====="
rm -rf obj_dir
CCACHE_DISABLE=1 make compile \
    CPU_ENABLE_ICACHE=1 CPU_ENABLE_DCACHE=1 \
    MEM_HIT_LATENCY=${HIT} MEM_MISS_LATENCY=${MISS} \
    -s
BIN_WITH="${LOG_DIR}/Vtb_with_cache"
cp obj_dir/Vtb_riscv32i_cpu "${BIN_WITH}"
echo "编译完成"

echo ""
echo "===== 运行 microbench (有 Cache) ====="
for bench in ${WORKLOADS}; do
    MEM_FILE="${MEM_DIR}/${bench}.mem"
    if [ ! -f "${MEM_FILE}" ]; then
        echo "[SKIP] ${bench}: .mem 文件不存在"
        continue
    fi
    LOG="${LOG_DIR}/${bench}_with_cache.log"
    echo -n "  ${bench} ... "
    SIM_MAX_CYCLES=0 "${BIN_WITH}" "${MEM_FILE}" > "${LOG}" 2>&1
    if grep -q "hit_good_trap" "${LOG}"; then
        IPC=$(grep 'IPC=' "${LOG}" | tail -1 | grep -oP 'IPC=\K[0-9.]+' || true)
        CYCLES=$(grep 'Simulation finished' "${LOG}" | awk '{print $5}' || true)
        echo "PASS  IPC=${IPC:-N/A}  cycles=${CYCLES:-?}"
    else
        echo "FAIL"
    fi
done

# ---------- 第二轮：无 Cache ----------
echo ""
echo "===== [2/2] 编译 (无 Cache: ICACHE=0 DCACHE=0) ====="
rm -rf obj_dir
CCACHE_DISABLE=1 make compile \
    CPU_ENABLE_ICACHE=0 CPU_ENABLE_DCACHE=0 \
    MEM_HIT_LATENCY=${HIT} MEM_MISS_LATENCY=${MISS} \
    -s
BIN_NO="${LOG_DIR}/Vtb_no_cache"
cp obj_dir/Vtb_riscv32i_cpu "${BIN_NO}"
echo "编译完成"

echo ""
echo "===== 运行 microbench (无 Cache) ====="
for bench in ${WORKLOADS}; do
    MEM_FILE="${MEM_DIR}/${bench}.mem"
    if [ ! -f "${MEM_FILE}" ]; then
        echo "[SKIP] ${bench}: .mem 文件不存在"
        continue
    fi
    LOG="${LOG_DIR}/${bench}_no_cache.log"
    echo -n "  ${bench} ... "
    SIM_MAX_CYCLES=0 "${BIN_NO}" "${MEM_FILE}" > "${LOG}" 2>&1
    if grep -q "hit_good_trap" "${LOG}"; then
        IPC=$(grep 'IPC=' "${LOG}" | tail -1 | grep -oP 'IPC=\K[0-9.]+' || true)
        CYCLES=$(grep 'Simulation finished' "${LOG}" | awk '{print $5}' || true)
        echo "PASS  IPC=${IPC:-N/A}  cycles=${CYCLES:-?}"
    else
        echo "FAIL"
    fi
done

# ---------- 汇总对比 ----------
echo ""
SUMMARY="${LOG_DIR}/summary.txt"
{
echo "============================================================"
echo "  microbench IPC 对比 (HIT=${HIT}, MISS=${MISS} cycles)"
echo "============================================================"
printf "%-8s  %8s %10s  %8s %10s  %6s\n" \
    "bench" "IPC(+$)" "cycles(+$)" "IPC(-$)" "cycles(-$)" "加速比"
echo "------------------------------------------------------------"
for bench in ${WORKLOADS}; do
    LOG_W="${LOG_DIR}/${bench}_with_cache.log"
    LOG_N="${LOG_DIR}/${bench}_no_cache.log"
    [ ! -f "${LOG_W}" ] && continue
    [ ! -f "${LOG_N}" ] && continue

    PASS_W=$(grep -q "hit_good_trap" "${LOG_W}" && echo 1 || echo 0)
    PASS_N=$(grep -q "hit_good_trap" "${LOG_N}" && echo 1 || echo 0)

    if [ "${PASS_W}" = "1" ] && [ "${PASS_N}" = "1" ]; then
        CYC_W=$(grep 'Simulation finished' "${LOG_W}" | awk '{print $5}')
        CYC_N=$(grep 'Simulation finished' "${LOG_N}" | awk '{print $5}')
        IPC_W=$(grep 'IPC=' "${LOG_W}" | tail -1 | grep -oP 'IPC=\K[0-9.]+')
        IPC_N=$(grep 'IPC=' "${LOG_N}" | tail -1 | grep -oP 'IPC=\K[0-9.]+')
        if [ -n "${CYC_N}" ] && [ -n "${CYC_W}" ] && [ "${CYC_W}" -gt 0 ]; then
            SPEEDUP=$(awk "BEGIN{printf \"%.2f\", ${CYC_N}/${CYC_W}}")
        else
            SPEEDUP="?"
        fi
        printf "%-8s  %8s %10s  %8s %10s  %6sx\n" \
            "${bench}" "${IPC_W:-?}" "${CYC_W:-?}" "${IPC_N:-?}" "${CYC_N:-?}" "${SPEEDUP}"
    else
        STATUS_W=$([ "${PASS_W}" = "1" ] && echo PASS || echo FAIL)
        STATUS_N=$([ "${PASS_N}" = "1" ] && echo PASS || echo FAIL)
        printf "%-8s  %8s %10s  %8s %10s\n" \
            "${bench}" "${STATUS_W}" "-" "${STATUS_N}" "-"
    fi
done
echo "------------------------------------------------------------"
echo "日志详情: ${LOG_DIR}"
echo "============================================================"
} | tee "${SUMMARY}"

