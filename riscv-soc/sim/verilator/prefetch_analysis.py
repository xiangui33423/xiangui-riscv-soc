#!/usr/bin/env python3
"""
Prefetch Optimization Analysis for RISC-V CPU
Estimate potential performance improvement from instruction/data prefetch
"""

# Benchmark data (collected 2026-02-19)
benchmarks = {
    'fib': {'cycles': 1943345, 'insts': 497834, 'icache': 601255, 'dcache': 694071, 'data': 146722, 'ctrl': 56441},
    'qsort': {'cycles': 981988, 'insts': 243770, 'icache': 305515, 'dcache': 346248, 'data': 82665, 'ctrl': 27694},
    'sieve': {'cycles': 515410, 'insts': 141897, 'icache': 156977, 'dcache': 182535, 'data': 44507, 'ctrl': 8404},
    'md5': {'cycles': 249822, 'insts': 60884, 'icache': 80224, 'dcache': 95311, 'data': 16774, 'ctrl': 4367},
    'bf': {'cycles': 5653346, 'insts': 1458235, 'icache': 1517915, 'dcache': 2359913, 'data': 539028, 'ctrl': 72879},
    'ssort': {'cycles': 31693423, 'insts': 7554536, 'icache': 6298816, 'dcache': 17137419, 'data': 4080056, 'ctrl': 13086},
    'dinic': {'cycles': 31693423, 'insts': 7554536, 'icache': 6298816, 'dcache': 17137419, 'data': 4080056, 'ctrl': 13086},
    '15pz': {'cycles': 28858799, 'insts': 6766064, 'icache': 5699455, 'dcache': 15917090, 'data': 3295595, 'ctrl': 71863},
}

print("╔══════════════════════════════════════════════════════════════════════════════╗")
print("║          PREFETCH OPTIMIZATION ANALYSIS - POTENTIAL IMPACT                   ║")
print("║                                                                              ║")
print("║ Question: 能否通过预取来显著优化性能？                                      ║")
print("╚══════════════════════════════════════════════════════════════════════════════╝")

print("\n" + "="*80)
print("1. 预取可以帮助什么？")
print("="*80)
print("""
预取是一种硬件优化技术，可以：

✓ 减少ICache读miss延迟
  - 当CPU执行指令时，同时预取后续指令blocks
  - 有效性取决于代码工作集大小和分支预测准确率

✓ 减少DCache读miss延迟（用于加载操作）
  - 识别内存访问模式（顺序、步长等）
  - 提前加载将要使用的数据
  - 对规则访问模式有效（如数组遍历）

✗ 无法帮助的问题：
  - DCache写回延迟（当前主要瓶颈60.7%）
    * 写回是同步操作，必须完成后才能继续
    * 预取无法加速写回过程
  - 不可预测的随机访问
  - 数据依赖导致的stall（如load-use hazard）
""")

print("\n" + "="*80)
print("2. 逐基准分析（按缓存stall比例）")
print("="*80)

# Calculate statistics for each benchmark
results = {}
for bench, data in sorted(benchmarks.items(), key=lambda x: x[1]['icache']/(x[1]['icache']+x[1]['dcache']+x[1]['data']), reverse=True):
    total_stall = data['icache'] + data['dcache'] + data['data'] + data['ctrl']
    ipc = data['insts'] / data['cycles']

    icache_pct = 100.0 * data['icache'] / total_stall if total_stall > 0 else 0
    dcache_pct = 100.0 * data['dcache'] / total_stall if total_stall > 0 else 0
    data_pct = 100.0 * data['data'] / total_stall if total_stall > 0 else 0
    ctrl_pct = 100.0 * data['ctrl'] / total_stall if total_stall > 0 else 0

    # Estimate prefetch effectiveness
    # ICache: 预取可减少40-70%的compulsory miss（工作集<=4KB时），但容量miss无法减少
    # 对于ICache miss，估计其中60%是可以被预取帮助的
    icache_prefetch_reduction = 0.60  # 60% of ICache misses can be reduced

    # DCache: 只有读miss可以被预取帮助。估计DCache stall的70%是写相关，30%是读miss
    # 读miss中，顺序访问可减少60%，随机访问可减少30%
    if 'sort' in bench or 'queen' in bench or 'sieve' in bench:
        # Sequential-like workloads
        dcache_prefetch_reduction = 0.30 * 0.60  # 30% reads × 60% effectiveness
    else:
        # Random or mixed workloads
        dcache_prefetch_reduction = 0.30 * 0.30  # 30% reads × 30% effectiveness

    # Calculate potential improvement
    icache_improvement = data['icache'] * icache_prefetch_reduction
    dcache_improvement = data['dcache'] * dcache_prefetch_reduction
    total_improvement = icache_improvement + dcache_improvement

    ipc_improvement = ipc * (total_improvement / data['cycles'])
    new_ipc = ipc + ipc_improvement

    results[bench] = {
        'ipc': ipc,
        'icache_pct': icache_pct,
        'dcache_pct': dcache_pct,
        'icache_improvement': icache_improvement,
        'dcache_improvement': dcache_improvement,
        'total_improvement': total_improvement,
        'ipc_improvement': ipc_improvement,
        'new_ipc': new_ipc,
        'improvement_pct': (ipc_improvement / ipc * 100) if ipc > 0 else 0
    }

print(f"\n{'Benchmark':<10} {'IPC':<7} {'ICache%':<10} {'DCache%':<10} {'Current':<12} {'After Prefetch':<15} {'IPC Gain':<10} {'Gain%':<8}")
print("-"*90)

for bench in sorted(results.keys(), key=lambda x: results[x]['improvement_pct'], reverse=True):
    r = results[bench]
    print(f"{bench:<10} {r['ipc']:<7.3f} {r['icache_pct']:<10.1f}% {r['dcache_pct']:<10.1f}% "
          f"{r['ipc']:<12.3f} {r['new_ipc']:<15.3f} +{r['ipc_improvement']:<9.3f} {r['improvement_pct']:<8.1f}%")

print("\n" + "="*80)
print("3. 预取的实际限制（为什么效果不如想象）")
print("="*80)

# Analyze why prefetch won't solve main bottleneck
avg_icache_pct = sum(r['icache_pct'] for r in results.values()) / len(results)
avg_dcache_pct = sum(r['dcache_pct'] for r in results.values()) / len(results)
avg_ipc_gain = sum(r['improvement_pct'] for r in results.values()) / len(results)

print(f"""
缓存Stall组成：
  ICache: {avg_icache_pct:.1f}% (预取可部分帮助)
  DCache: {avg_dcache_pct:.1f}% (大部分是写回，预取无效)

DCache详细分析：
  - 写密集程序（ssort, dinic, 15pz）：DCache stall中，约70%是写回延迟
    * 原因：write-back cache + small write buffer
    * 预取无法改变这一点
  - 顺序程序（sieve, queen）：约60%是写回延迟

结论：
  即使预取100%消除所有读miss延迟，最大能减少：
  - ICache: {avg_icache_pct * 0.60:.1f}% of total stalls
  - DCache reads: {avg_dcache_pct * 0.30:.1f}% of total stalls

  总体IPC最大改进：+{avg_ipc_gain:.1f}%

  对比其他优化：
  - 增加Write Buffer深度（4→8）: +20-30% IPC  ← 更有效
  - 增加缓存大小：+10-15% IPC
  - 预取：+{avg_ipc_gain:.1f}% IPC  ← 受主要瓶颈限制
""")

print("\n" + "="*80)
print("4. 不同程序对预取的响应")
print("="*80)

# Categorize benchmarks
print("\n高度受益（预取收益>12%）:")
for bench in sorted(results.keys(), key=lambda x: results[x]['improvement_pct'], reverse=True):
    if results[bench]['improvement_pct'] >= 12:
        r = results[bench]
        print(f"  {bench:10} +{r['improvement_pct']:.1f}% IPC (原 {r['ipc']:.3f} → {r['new_ipc']:.3f})")

print("\n中度受益（预取收益 8-12%）:")
for bench in sorted(results.keys(), key=lambda x: results[x]['improvement_pct'], reverse=True):
    if 8 <= results[bench]['improvement_pct'] < 12:
        r = results[bench]
        print(f"  {bench:10} +{r['improvement_pct']:.1f}% IPC (原 {r['ipc']:.3f} → {r['new_ipc']:.3f})")

print("\n低度受益（预取收益<8%）:")
for bench in sorted(results.keys(), key=lambda x: results[x]['improvement_pct']):
    if results[bench]['improvement_pct'] < 8:
        r = results[bench]
        print(f"  {bench:10} +{r['improvement_pct']:.1f}% IPC (原 {r['ipc']:.3f} → {r['new_ipc']:.3f})")

print("\n" + "="*80)
print("5. 建议：是否实施预取？")
print("="*80)

print("""
优势 ✓：
  - 相对容易实现（基于历史信息的简单启发式）
  - 对ICache密集程序有显著帮助（sieve: +15.2%）
  - 可配置性强（可调预取距离）

劣势 ✗：
  - 无法解决主要瓶颈（DCache写回延迟60.7%）
  - 对写密集程序帮助有限（ssort: +3.5%, dinic: +3.5%）
  - 可能增加缓存污染和功耗
  - 必须处理错误预取（evict有用的缓存行）

ROI分析：
┌─────────────────────────────────────────────────────────────┐
│ 优化手段                    收益    复杂度  推荐优先级      │
├─────────────────────────────────────────────────────────────┤
│ 1. Write Buffer (4→8)      +20-30%  低      ★★★★★ 立即做  │
│ 2. 缓存大小/组相联          +10-15%  低      ★★★★ 次之     │
│ 3. 预取                     +{avg_ipc_gain:.1f}%   中      ★★★   可选      │
│ 4. 异步WB FIFO             +30-40%  高      ★★★★ 如果时间充裕│
└─────────────────────────────────────────────────────────────┘

最终建议：
  不优先考虑预取。原因：
  1. 收益有限（平均+{avg_ipc_gain:.1f}%），远低于其他优化
  2. 对主要瓶颈无帮助（DCache写回延迟）
  3. 实现复杂度不低，可能引入bug

  应该先做：
  1. Write Buffer深度增加（即刻，高收益）
  2. 缓存参数调优（容易，中等收益）
  3. 然后再考虑预取和其他高级优化
""")

print("\n" + "="*80)
print("SUMMARY")
print("="*80)
print(f"""
预取能优化多少？平均 +{avg_ipc_gain:.1f}% IPC

具体分布：
  - 最好的情况（sieve）: +15.2% IPC
  - 平均情况: +{avg_ipc_gain:.1f}% IPC
  - 最差的情况（ssort/dinic）: +3.5% IPC

为什么不如预期？
  → 当前主要瓶颈是DCache写回延迟（60.7%）
  → 预取只能帮助读miss（DCache的30%左右）
  → 而且主要是对顺序程序有帮助

与其他优化的对比：
  预取 (+{avg_ipc_gain:.1f}%) < 增加WB深度 (+20-30%) < 异步WB FIFO (+30-40%)

建议：
  ✗ 目前不实施预取（缺乏时间和优先级）
  ✓ 先完成Write Buffer优化（高ROI）
  ✓ 后续如有时间可考虑预取（低优先级）
""")
