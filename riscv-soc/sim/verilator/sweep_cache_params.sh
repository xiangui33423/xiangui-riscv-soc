#!/bin/bash
# sweep_cache_params.sh
# 对三个维度进行 cache 参数 sweep，汇报各 microbench 的平均 IPC 和加速比
#
# 维度1: cache 容量    (1-way, 32B line): 2KB / 4KB(基准) / 8KB / 16KB
# 维度2: 组相联度      (4KB, 32B line)  : 1-way / 2-way / 4-way
# 维度3: cacheline 大小(4KB, 1-way)     : 16B / 32B(基准) / 64B
#
# 用法: ./sweep_cache_params.sh [HIT_LATENCY] [MISS_LATENCY]
#   HIT_LATENCY  默认 10
#   MISS_LATENCY 默认 40

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MEM_DIR="${SCRIPT_DIR}/../../software/workload/ucas-cod/benchmark/simple_test/microbench/riscv32/sim"

HIT=${1:-10}
MISS=${2:-40}
WORKLOADS="fib qsort sieve queen md5 bf ssort dinic 15pz"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_DIR="${SCRIPT_DIR}/logs/sweep_${TIMESTAMP}"
mkdir -p "${LOG_DIR}"

echo "日志目录: ${LOG_DIR}"
echo "内存延迟: HIT=${HIT} 周期, MISS=${MISS} 周期"
echo ""

# ============================================================
# 工具函数
# ============================================================

# 编译一个配置，将可执行文件保存为 $2
compile_config() {
    local label="$1"
    local out_bin="$2"
    local size="$3"
    local ways="$4"
    local line="$5"
    local icache="${6:-1}"
    local dcache="${7:-1}"

    echo -n "  编译 [${label}] ... "
    rm -rf "${SCRIPT_DIR}/obj_dir"
    CCACHE_DISABLE=1 make -C "${SCRIPT_DIR}" compile \
        CPU_ENABLE_ICACHE="${icache}" CPU_ENABLE_DCACHE="${dcache}" \
        CPU_CACHE_SIZE="${size}" CPU_CACHE_WAYS="${ways}" CPU_CACHE_LINE="${line}" \
        MEM_HIT_LATENCY="${HIT}" MEM_MISS_LATENCY="${MISS}" \
        -s
    cp "${SCRIPT_DIR}/obj_dir/Vtb_riscv32i_cpu" "${out_bin}"
    echo "完成"
}

# 运行所有 workload，将 log 存入 $LOG_DIR/<bench>_<tag>.log
# 返回（echo）空格分隔的 "avg_ipc total_bench_passed"
run_all() {
    local bin="$1"
    local tag="$2"
    local pass_cnt=0
    local ipc_sum=0

    for bench in ${WORKLOADS}; do
        MEM_FILE="${MEM_DIR}/${bench}.mem"
        if [ ! -f "${MEM_FILE}" ]; then continue; fi
        LOG="${LOG_DIR}/${bench}_${tag}.log"
        SIM_MAX_CYCLES=0 "${bin}" "${MEM_FILE}" > "${LOG}" 2>&1
        if grep -q "hit_good_trap" "${LOG}"; then
            IPC=$(grep 'IPC=' "${LOG}" | tail -1 | grep -oP 'IPC=\K[0-9.]+' || echo "0")
            ipc_sum=$(awk "BEGIN{printf \"%.4f\", ${ipc_sum}+${IPC}}")
            pass_cnt=$((pass_cnt + 1))
        fi
    done

    local n_wl
    n_wl=$(echo "${WORKLOADS}" | wc -w)
    local avg
    if [ "${pass_cnt}" -gt 0 ]; then
        avg=$(awk "BEGIN{printf \"%.4f\", ${ipc_sum}/${pass_cnt}}")
    else
        avg="0"
    fi
    echo "${avg} ${pass_cnt}/${n_wl}"
}

# ============================================================
# 获取基准（4KB 1-way 32B）数据
# ============================================================
BASE_LABEL="4KB-1W-32B"
BASE_BIN="${LOG_DIR}/bin_${BASE_LABEL}"
compile_config "${BASE_LABEL}" "${BASE_BIN}" 4096 1 32

echo "  运行基准配置 [${BASE_LABEL}] ..."
read BASE_IPC BASE_PASS < <(run_all "${BASE_BIN}" "${BASE_LABEL}")
echo "  基准平均 IPC = ${BASE_IPC}  (${BASE_PASS} passed)"
echo ""

# ============================================================
# 维度1: Cache 容量 sweep (1-way, 32B)
# ============================================================
SIZE_CONFIGS="2048 4096 8192 16384"

RESULT_SIZE=""
for size in ${SIZE_CONFIGS}; do
    label="${size}B-1W-32B"
    bin_path="${LOG_DIR}/bin_${label}"
    kb=$((size / 1024))

    if [ "${size}" = "4096" ]; then
        # 基准已编译
        cp "${BASE_BIN}" "${bin_path}"
    else
        compile_config "${label}" "${bin_path}" "${size}" 1 32
    fi

    echo "  运行 [${label}] ..."
    read avg_ipc pass_info < <(run_all "${bin_path}" "${label}")
    speedup=$(awk "BEGIN{if(${BASE_IPC}>0) printf \"%.2f\", ${avg_ipc}/${BASE_IPC}; else print \"?\"}")
    RESULT_SIZE="${RESULT_SIZE}|${kb}KB|1-way|32B|${avg_ipc}|${pass_info}|${speedup}x"
    echo "  avg IPC=${avg_ipc}  pass=${pass_info}  vs base=${speedup}x"
done
echo ""

# ============================================================
# 维度2: 组相联度 sweep (4KB, 32B)
# ============================================================
WAYS_CONFIGS="1 2 4"

RESULT_WAYS=""
for ways in ${WAYS_CONFIGS}; do
    label="4KB-${ways}W-32B"
    bin_path="${LOG_DIR}/bin_${label}"

    if [ "${ways}" = "1" ]; then
        [ "${BASE_BIN}" != "${bin_path}" ] && cp "${BASE_BIN}" "${bin_path}" || bin_path="${BASE_BIN}"
    else
        compile_config "${label}" "${bin_path}" 4096 "${ways}" 32
    fi

    echo "  运行 [${label}] ..."
    read avg_ipc pass_info < <(run_all "${bin_path}" "${label}")
    speedup=$(awk "BEGIN{if(${BASE_IPC}>0) printf \"%.2f\", ${avg_ipc}/${BASE_IPC}; else print \"?\"}")
    RESULT_WAYS="${RESULT_WAYS}|4KB|${ways}-way|32B|${avg_ipc}|${pass_info}|${speedup}x"
    echo "  avg IPC=${avg_ipc}  pass=${pass_info}  vs base=${speedup}x"
done
echo ""

# ============================================================
# 维度3: Cacheline 大小 sweep (4KB, 1-way)
# ============================================================
LINE_CONFIGS="16 32 64"

RESULT_LINE=""
for line in ${LINE_CONFIGS}; do
    label="4KB-1W-${line}B"
    bin_path="${LOG_DIR}/bin_${label}"

    if [ "${line}" = "32" ]; then
        [ "${BASE_BIN}" != "${bin_path}" ] && cp "${BASE_BIN}" "${bin_path}" || bin_path="${BASE_BIN}"
    else
        compile_config "${label}" "${bin_path}" 4096 1 "${line}"
    fi

    echo "  运行 [${label}] ..."
    read avg_ipc pass_info < <(run_all "${bin_path}" "${label}")
    speedup=$(awk "BEGIN{if(${BASE_IPC}>0) printf \"%.2f\", ${avg_ipc}/${BASE_IPC}; else print \"?\"}")
    RESULT_LINE="${RESULT_LINE}|4KB|1-way|${line}B|${avg_ipc}|${pass_info}|${speedup}x"
    echo "  avg IPC=${avg_ipc}  pass=${pass_info}  vs base=${speedup}x"
done
echo ""

# ============================================================
# 汇总表
# ============================================================
SUMMARY="${LOG_DIR}/summary.txt"
{
echo "================================================================="
echo "  Cache 参数 Sweep 汇总 (HIT=${HIT}, MISS=${MISS} cycles)"
echo "================================================================="
printf "%-18s  %-6s  %-6s  %8s  %8s\n" \
    "配置" "passed" "vs base" "avg IPC" "说明"
echo "-----------------------------------------------------------------"

echo "--- 维度1: 容量 (1-way, 32B line) ---"
for size in ${SIZE_CONFIGS}; do
    kb=$((size / 1024))
    label="${size}B-1W-32B"
    # parse from RESULT_SIZE
    entry=$(echo "${RESULT_SIZE}" | tr '|' '\n' | grep -A6 "^${kb}KB$" | head -7 | tr '\n' '|' || true)
    # simpler: re-grep logs
    avg_ipc=""
    pass_info=""
    speedup=""
    for bench in ${WORKLOADS}; do
        LOG="${LOG_DIR}/${bench}_${label}.log"
        [ -f "${LOG}" ] || continue
        if grep -q "hit_good_trap" "${LOG}"; then
            IPC=$(grep 'IPC=' "${LOG}" | tail -1 | grep -oP 'IPC=\K[0-9.]+' || echo "0")
            avg_ipc=$(awk "BEGIN{printf \"%.4f\", ${avg_ipc:-0}+${IPC}}")
        fi
    done
    cnt=0
    total=0
    for bench in ${WORKLOADS}; do
        LOG="${LOG_DIR}/${bench}_${label}.log"
        [ -f "${LOG}" ] || continue
        total=$((total+1))
        grep -q "hit_good_trap" "${LOG}" && cnt=$((cnt+1)) || true
    done
    if [ "${cnt}" -gt 0 ]; then
        avg_ipc=$(awk "BEGIN{printf \"%.4f\", ${avg_ipc}/${cnt}}")
        speedup=$(awk "BEGIN{if(${BASE_IPC}>0) printf \"%.2f\", ${avg_ipc}/${BASE_IPC}; else print \"?\"}")
    else
        avg_ipc="0"; speedup="?"
    fi
    marker=""
    [ "${size}" = "4096" ] && marker="(基准)"
    printf "  %-16s  %3d/%-2d  %7sx  %8s  %s\n" \
        "${kb}KB/1W/32B" "${cnt}" "${total}" "${speedup}" "${avg_ipc}" "${marker}"
done
echo ""

echo "--- 维度2: 组相联度 (4KB, 32B line) ---"
for ways in ${WAYS_CONFIGS}; do
    label="4KB-${ways}W-32B"
    avg_ipc=0; cnt=0; total=0
    for bench in ${WORKLOADS}; do
        LOG="${LOG_DIR}/${bench}_${label}.log"
        [ -f "${LOG}" ] || continue
        total=$((total+1))
        if grep -q "hit_good_trap" "${LOG}"; then
            IPC=$(grep 'IPC=' "${LOG}" | tail -1 | grep -oP 'IPC=\K[0-9.]+' || echo "0")
            avg_ipc=$(awk "BEGIN{printf \"%.4f\", ${avg_ipc}+${IPC}}")
            cnt=$((cnt+1))
        fi
    done
    if [ "${cnt}" -gt 0 ]; then
        avg_ipc=$(awk "BEGIN{printf \"%.4f\", ${avg_ipc}/${cnt}}")
        speedup=$(awk "BEGIN{if(${BASE_IPC}>0) printf \"%.2f\", ${avg_ipc}/${BASE_IPC}; else print \"?\"}")
    else
        avg_ipc="0"; speedup="?"
    fi
    marker=""
    [ "${ways}" = "1" ] && marker="(基准)"
    printf "  %-16s  %3d/%-2d  %7sx  %8s  %s\n" \
        "4KB/${ways}W/32B" "${cnt}" "${total}" "${speedup}" "${avg_ipc}" "${marker}"
done
echo ""

echo "--- 维度3: Cacheline 大小 (4KB, 1-way) ---"
for line in ${LINE_CONFIGS}; do
    label="4KB-1W-${line}B"
    avg_ipc=0; cnt=0; total=0
    for bench in ${WORKLOADS}; do
        LOG="${LOG_DIR}/${bench}_${label}.log"
        [ -f "${LOG}" ] || continue
        total=$((total+1))
        if grep -q "hit_good_trap" "${LOG}"; then
            IPC=$(grep 'IPC=' "${LOG}" | tail -1 | grep -oP 'IPC=\K[0-9.]+' || echo "0")
            avg_ipc=$(awk "BEGIN{printf \"%.4f\", ${avg_ipc}+${IPC}}")
            cnt=$((cnt+1))
        fi
    done
    if [ "${cnt}" -gt 0 ]; then
        avg_ipc=$(awk "BEGIN{printf \"%.4f\", ${avg_ipc}/${cnt}}")
        speedup=$(awk "BEGIN{if(${BASE_IPC}>0) printf \"%.2f\", ${avg_ipc}/${BASE_IPC}; else print \"?\"}")
    else
        avg_ipc="0"; speedup="?"
    fi
    marker=""
    [ "${line}" = "32" ] && marker="(基准)"
    printf "  %-16s  %3d/%-2d  %7sx  %8s  %s\n" \
        "4KB/1W/${line}B" "${cnt}" "${total}" "${speedup}" "${avg_ipc}" "${marker}"
done
echo ""
echo "================================================================="
echo "日志详情: ${LOG_DIR}"
echo "================================================================="
} | tee "${SUMMARY}"
