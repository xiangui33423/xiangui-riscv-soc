#!/bin/bash
set -e

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SIM_DIR="${REPO_ROOT}/sim/verilator"
MEM_DIR="${REPO_ROOT}/software/workload/ucas-cod/benchmark/simple_test/microbench/riscv32/sim"

# Support multiple workloads passed as args, or use defaults.
WORKLOADS="${*:-fib qsort sieve queen md5 bf ssort dinic 15pz}"
SIM_MAX_CYCLES="${SIM_MAX_CYCLES:-0}"
CPU_ENABLE_ICACHE="${CPU_ENABLE_ICACHE:-}"
CPU_ENABLE_DCACHE="${CPU_ENABLE_DCACHE:-}"
CPU_CACHE_SIZE="${CPU_CACHE_SIZE:-}"
CPU_CACHE_WAYS="${CPU_CACHE_WAYS:-}"
CPU_CACHE_LINE="${CPU_CACHE_LINE:-}"
CPU_DCACHE_SIZE="${CPU_DCACHE_SIZE:-}"
CPU_DCACHE_WAYS="${CPU_DCACHE_WAYS:-}"
CPU_DCACHE_LINE="${CPU_DCACHE_LINE:-}"
USE_GSHARE="${USE_GSHARE:-0}"
BUILD_CFG_FILE="${SIM_DIR}/obj_dir/.sim_build_cfg"

LOG_DIR="${SIM_DIR}/logs/microbench_$(date +%Y%m%d_%H%M%S)"
mkdir -p "${LOG_DIR}"
echo "日志保存在: ${LOG_DIR}"
if [ "${SIM_MAX_CYCLES}" = "0" ]; then
    echo "Max cycles: unlimited"
else
    echo "Max cycles: ${SIM_MAX_CYCLES}"
fi
if [ "${USE_GSHARE}" = "1" ]; then
    echo "Branch predictor: gshare (USE_GSHARE=${USE_GSHARE})"
else
    echo "Branch predictor: default BTB"
fi

cd "${SIM_DIR}"

PASS=0
FAIL=0
TOTAL=0

CURRENT_BUILD_CFG=$(
    cat <<EOF
CPU_ENABLE_ICACHE=${CPU_ENABLE_ICACHE}
CPU_ENABLE_DCACHE=${CPU_ENABLE_DCACHE}
CPU_CACHE_SIZE=${CPU_CACHE_SIZE}
CPU_CACHE_WAYS=${CPU_CACHE_WAYS}
CPU_CACHE_LINE=${CPU_CACHE_LINE}
CPU_DCACHE_SIZE=${CPU_DCACHE_SIZE}
CPU_DCACHE_WAYS=${CPU_DCACHE_WAYS}
CPU_DCACHE_LINE=${CPU_DCACHE_LINE}
USE_GSHARE=${USE_GSHARE}
EOF
)

NEED_REBUILD=0
if [ ! -x "${SIM_DIR}/obj_dir/Vtb_riscv32i_cpu" ] || [ "${REBUILD:-0}" = "1" ]; then
    NEED_REBUILD=1
elif [ ! -f "${BUILD_CFG_FILE}" ] || [ "$(cat "${BUILD_CFG_FILE}")" != "${CURRENT_BUILD_CFG}" ]; then
    NEED_REBUILD=1
fi

if [ "${NEED_REBUILD}" = "1" ]; then
    echo "Compiling simulator..."
    MAKE_VARS=()
    [ -n "${CPU_ENABLE_ICACHE}" ] && MAKE_VARS+=(CPU_ENABLE_ICACHE="${CPU_ENABLE_ICACHE}")
    [ -n "${CPU_ENABLE_DCACHE}" ] && MAKE_VARS+=(CPU_ENABLE_DCACHE="${CPU_ENABLE_DCACHE}")
    [ -n "${CPU_CACHE_SIZE}" ] && MAKE_VARS+=(CPU_CACHE_SIZE="${CPU_CACHE_SIZE}")
    [ -n "${CPU_CACHE_WAYS}" ] && MAKE_VARS+=(CPU_CACHE_WAYS="${CPU_CACHE_WAYS}")
    [ -n "${CPU_CACHE_LINE}" ] && MAKE_VARS+=(CPU_CACHE_LINE="${CPU_CACHE_LINE}")
    [ -n "${CPU_DCACHE_SIZE}" ] && MAKE_VARS+=(CPU_DCACHE_SIZE="${CPU_DCACHE_SIZE}")
    [ -n "${CPU_DCACHE_WAYS}" ] && MAKE_VARS+=(CPU_DCACHE_WAYS="${CPU_DCACHE_WAYS}")
    [ -n "${CPU_DCACHE_LINE}" ] && MAKE_VARS+=(CPU_DCACHE_LINE="${CPU_DCACHE_LINE}")
    [ "${USE_GSHARE}" = "1" ] && MAKE_VARS+=(USE_GSHARE=1)
    CCACHE_DISABLE=1 make clean -s
    CCACHE_DISABLE=1 make compile -s "${MAKE_VARS[@]}"
    printf "%s\n" "${CURRENT_BUILD_CFG}" > "${BUILD_CFG_FILE}"
fi

for bench in ${WORKLOADS}; do
    MEM_FILE="${MEM_DIR}/${bench}.mem"
    if [ ! -f "${MEM_FILE}" ]; then
        echo "[SKIP] ${bench}: .mem 文件不存在"
        continue
    fi

    echo "=============================="
    echo "Running: ${bench}"
    echo "=============================="

    LOG="${LOG_DIR}/${bench}.log"
    SIM_MAX_CYCLES="${SIM_MAX_CYCLES}" ./obj_dir/Vtb_riscv32i_cpu "${MEM_FILE}" 2>&1 | tee "${LOG}"

    TOTAL=$((TOTAL + 1))
    if grep -q "hit_good_trap" "${LOG}"; then
        PERF_LINE=$(grep '^\[SIM\] cycles=' "${LOG}" | tail -1 || true)
        if [ -n "${PERF_LINE}" ]; then
            CYCLES=$(echo "${PERF_LINE}" | grep -oE 'cycles=[0-9]+' | cut -d= -f2)
            IPC=$(echo "${PERF_LINE}" | grep -oE 'IPC=[0-9]+(\.[0-9]+)?' | cut -d= -f2)
        else
            CYCLES=$(grep 'Simulation finished' "${LOG}" | awk '{print $5}' | tail -1)
            IPC=$(grep 'IPC=' "${LOG}" | tail -1 | sed -E 's/.*IPC=([0-9.]+).*/\1/')
        fi
        echo "[PASS] ${bench} (${CYCLES} cycles, IPC=${IPC:-?})"
        PASS=$((PASS + 1))
    else
        echo "[FAIL] ${bench}"
        FAIL=$((FAIL + 1))
    fi
    echo ""
done

SUMMARY="${LOG_DIR}/summary.txt"
{
echo "=============================="
echo "microbench 结果汇总"
echo "=============================="
printf "%-10s %-10s %-12s %s\n" "benchmark" "结果" "IPC" "周期数"
echo "------------------------------"
for bench in ${WORKLOADS}; do
    LOG="${LOG_DIR}/${bench}.log"
    [ ! -f "${LOG}" ] && continue
    if grep -q "hit_good_trap" "${LOG}"; then
        PERF_LINE=$(grep '^\[SIM\] cycles=' "${LOG}" | tail -1 || true)
        if [ -n "${PERF_LINE}" ]; then
            CYCLES=$(echo "${PERF_LINE}" | grep -oE 'cycles=[0-9]+' | cut -d= -f2)
            IPC=$(echo "${PERF_LINE}" | grep -oE 'IPC=[0-9]+(\.[0-9]+)?' | cut -d= -f2)
        else
            CYCLES=$(grep 'Simulation finished' "${LOG}" | awk '{print $5}' | tail -1)
            IPC=$(grep 'IPC=' "${LOG}" | tail -1 | sed -E 's/.*IPC=([0-9.]+).*/\1/')
        fi
        printf "%-10s %-10s %-12s %s\n" "${bench}" "PASS" "${IPC:-?}" "${CYCLES}"
    else
        printf "%-10s %-10s\n" "${bench}" "FAIL"
    fi
done
echo "------------------------------"
echo "总计: ${PASS} / ${TOTAL} passed"
echo "=============================="
} | tee "${SUMMARY}"
