# 第8章 缓存子系统设计

## 8.1 概述

本处理器配备两个独立的参数化缓存：

| 模块 | 文件 | 类型 | 策略 | AXI 数据总线 |
|------|------|------|------|-------------|
| ICache | `rtl/cache/icache.sv` | 只读指令缓存 | Read-Only，全行 Refill | **128-bit** |
| DCache | `rtl/cache/dcache.sv` | 读写数据缓存 | **Write-Back + Write-Allocate + Write Buffer（双 FSM）** | **128-bit** |

两个缓存的 CPU 侧接口均为 **32-bit** req/ack 握手，内存侧均采用 **128-bit AXI4-Lite** 总线，每次传输覆盖 16B 数据。

> **DCache 设计策略**：Write-Back（写命中仅更新 cache，标记 Dirty）+ Write-Allocate on Write Miss（写未命中时先 Refill 再写）+ Write Buffer（脏行驱逐时异步写回，与 Refill 并行）。

---

## 8.2 DCache 参数体系

### 8.2.1 顶层独立参数

DCache 在 CPU 顶层 (`rtl/core/riscv32i_cpu.sv`) 通过独立参数实例化，与 ICache 参数隔离：

```verilog
parameter int CPU_DCACHE_WAYS = 2,   // DCache 路数（独立于 ICache）
parameter int CPU_DCACHE_LINE = 16   // DCache cacheline 大小（字节）
```

Makefile 默认值与传入方式：

```makefile
CPU_DCACHE_WAYS ?= 2
CPU_DCACHE_LINE ?= 16
VFLAGS += -GCPU_DCACHE_WAYS=$(CPU_DCACHE_WAYS)
VFLAGS += -GCPU_DCACHE_LINE=$(CPU_DCACHE_LINE)
```

### 8.2.2 DCache 模块参数

```verilog
parameter int CACHE_SIZE = 4096,  // 总容量（字节），必须为 2 的幂
parameter int WAYS       = 2,     // 组相联路数（默认 2-way）
parameter int LINE_SIZE  = 16     // cacheline 大小（字节），必须为 128-bit AXI 的整数倍
```

**派生参数**（由 localparam 计算）：

```
OFFSET_BITS      = log2(LINE_SIZE)        // 行内偏移位宽（4b for 16B）
WORDS_PER_LINE   = LINE_SIZE / 8          // 每行 64-bit word 数（2 for 16B）
WORD_OFFSET_BITS = log2(WORDS_PER_LINE)   // word 索引位宽（1b for 16B）
NUM_SETS         = CACHE_SIZE / (WAYS × LINE_SIZE)
INDEX_BITS       = log2(NUM_SETS)
TAG_BITS         = 32 - INDEX_BITS - OFFSET_BITS
XFERS_PER_LINE   = WORDS_PER_LINE / 2    // 128-bit AXI 传输次数（1 for 16B）
WB_DEPTH         = 8                      // Write Buffer FIFO 深度（固定）
WB_IDX_BITS      = log2(WB_DEPTH)         // FIFO 指针低位宽（3b）
```

**默认参数（4KB / 2-way / 16B line → 128 sets）地址分解**：

```
[31:11] TAG (21b) | [10:4] INDEX (7b) | [3] WORD_OFFSET (1b) | [2] half | [1:0] byte
          ^                 ^                    ^                   ^
       128 sets          2-way set           2 个 64-bit word    选 32-bit 半字
```

---

## 8.3 内部存储结构

```verilog
logic [TAG_BITS-1:0] tag_array   [WAYS][NUM_SETS];
(* ram_style = "distributed" *)         // 使能异步读（全行读取用于 WB push）
logic [63:0]         data_ram    [WAYS][NUM_SETS * WORDS_PER_LINE];
logic                valid_array [WAYS][NUM_SETS];
logic                dirty_array [WAYS][NUM_SETS];
logic [WAY_BITS-1:0] replace_way [NUM_SETS];   // round-robin 替换指针
```

注：`data_ram` 使用线性索引 `{set_index, word_offset}` 寻址，设为 distributed RAM 以支持全行同步异步读取（用于 WB push 时读出整条 cacheline）。

---

## 8.4 ICache 设计

ICache 参数独立，默认配置为 **4KB / 1-way / 32B line**，通过 128-bit AXI4-Lite 与内存交互（只读，无写通道）。

### 8.4.1 状态机

```
        cpu_req
IDLE ──────────► READ_LOOKUP ──hit──► IDLE (cpu_ack=1)
                      │
                     miss
                      ▼
              REFILL_REQ ◄──────────────────────┐
                  │ mem_arready                  │
                  ▼                              │ refill_cnt < LAST
              REFILL_DATA ──mem_rvalid──────────►┘
                  │ refill_cnt == LAST
                  ▼
              READ_LOOKUP (重检命中)
```

### 8.4.2 命中延迟

**1 pipeline cycle**（IDLE→READ_LOOKUP，下一拍返回 cpu_ack）。

---

## 8.5 DCache 设计（双 FSM）

### 8.5.1 架构概述

DCache 采用**双 FSM** 架构，将 AXI 读通道与写通道完全分离：

| FSM | 名称 | AXI 通道 | 职责 |
|-----|------|----------|------|
| CPU FSM | `cpu_state` | AR/R（读通道） | 响应 CPU 请求、tag 比较、cache refill |
| WB FSM  | `wb_state`  | AW/W/B（写通道） | 独立排空 Write Buffer FIFO，写回脏行 |

两个 FSM **完全并发**：refill 进行时 WB drain 可同时进行，互不阻塞。

### 8.5.2 CPU FSM（5 states）

```verilog
typedef enum logic [2:0] {
    IDLE,         // 等待 CPU 请求
    READ_LOOKUP,  // 读请求 tag 比较
    WRITE_LOOKUP, // 写请求 tag 比较
    REFILL_REQ,   // 发送 AXI 读地址（AR 通道）
    REFILL_DATA   // 接收 AXI 读数据（R 通道），填充 cacheline
} cpu_state_e;
```

**状态转移**：

```
             cpu_req&&!we                cpu_req&&we
   IDLE ─────────────────► READ_LOOKUP  ──────────────► WRITE_LOOKUP
    ▲                           │                            │
    │                          hit                          hit
    │                           │                            │
    └───────────────────────────┴────────────────────────────┘
                                │
                               miss
                                │
                   dirty && wb_full?
                       /           \
                     YES             NO (或 !dirty)
                      |               |
                 stay (WB FSM      push WB if dirty
                  will pop)         → REFILL_REQ ◄──────┐
                                        │ mem_arready    │
                                    REFILL_DATA          │ cnt < LAST
                                        │ mem_rvalid ────┘
                                        │ cnt == LAST
                                   READ/WRITE_LOOKUP (重检，必中)
```

**关键点**：
- CPU FSM **只在 `wb_full` 且需要驱逐脏行时**停留在 LOOKUP 等待，其他情况立即推进
- 不存在独立的 WB_STALL 状态；停留在 READ_LOOKUP / WRITE_LOOKUP 本身即为等待条件
- WB push 在 LOOKUP miss 时进行：推入 FIFO，wb_wptr++，然后立即进入 REFILL_REQ

### 8.5.3 WB FSM（4 states，完全独立）

```verilog
typedef enum logic [1:0] {
    WB_IDLE,        // FIFO 空则等待；非空立即开始 drain
    WB_DRAIN_ADDR,  // 发送 AXI 写地址（AW 通道）
    WB_DRAIN_DATA,  // 发送 AXI 写数据（W 通道）
    WB_DRAIN_RESP   // 等待 AXI 写响应（B 通道）；收到后 pop FIFO
} wb_state_e;
```

**状态转移**：

```
WB_IDLE ──!wb_empty──► WB_DRAIN_ADDR ──mem_awready──► WB_DRAIN_DATA
   ▲                                                        │
   │                                               mem_wready
   │                                                        ▼
   │ (cnt==LAST)                              WB_DRAIN_RESP ──mem_bvalid──┐
   └──────────────────────────────────────────────────                    │
                                                      ▲   cnt < LAST      │
                                                      └── WB_DRAIN_ADDR ◄─┘
```

**关键点**：
- WB FSM **不依赖 CPU FSM 状态**，随时可以 drain
- 每个 FIFO entry 的完整 cacheline 分 `XFERS_PER_LINE` 次 128-bit 传输（默认 16B line = 1 次传输）
- `wb_drain_cnt` 记录当前 entry 内的传输计数；最后一次 bvalid 时 pop FIFO（wb_rptr++）

### 8.5.4 AXI 通道分配

```verilog
// --- 读通道：CPU FSM 独占 ---
assign mem_arvalid = (cpu_state_curr == REFILL_REQ);
assign mem_araddr  = {refill_base_addr[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}} |
                     (32'(refill_cnt) << 4);
assign mem_arprot  = 3'b000;
assign mem_rready  = (cpu_state_curr == REFILL_DATA);

// --- 写通道：WB FSM 独占 ---
assign mem_awvalid = (wb_state_curr == WB_DRAIN_ADDR);
assign mem_awaddr  = {wb_addr[wb_rptr_idx][31:OFFSET_BITS], {OFFSET_BITS{1'b0}}} |
                     (32'(wb_drain_cnt) << 4);
assign mem_awprot  = 3'b000;
assign mem_wvalid  = (wb_state_curr == WB_DRAIN_DATA);
assign mem_wdata   = wb_data[wb_rptr_idx] >> (32'(wb_drain_cnt) << 7);
assign mem_wstrb   = 16'hFFFF;
assign mem_bready  = (wb_state_curr == WB_DRAIN_RESP);
```

两个 FSM 可同时 assert `mem_arvalid` 和 `mem_awvalid`，`axi_memory.sv` 有独立的读写队列支持并发。

### 8.5.5 Write Buffer FIFO 设计

#### 存储结构

```verilog
logic [31:0]            wb_addr [WB_DEPTH];          // 每 entry 的 cacheline 基地址
logic [LINE_SIZE*8-1:0] wb_data [WB_DEPTH];          // 每 entry 的完整脏行数据
logic [WB_IDX_BITS:0]   wb_wptr;                     // 写指针（WB_IDX_BITS+1 位）
logic [WB_IDX_BITS:0]   wb_rptr;                     // 读指针（WB_IDX_BITS+1 位）
```

#### 满/空判断（extra-MSB 方式）

```verilog
// 满：MSB 不同，低位相同（绕回一圈）
assign wb_full  = (wb_wptr[WB_IDX_BITS]     != wb_rptr[WB_IDX_BITS]) &&
                  (wb_wptr[WB_IDX_BITS-1:0] == wb_rptr[WB_IDX_BITS-1:0]);
// 空：两指针完全相等
assign wb_empty = (wb_wptr == wb_rptr);
```

| 操作 | 执行方 | 条件 |
|------|--------|------|
| push（wb_wptr++） | CPU FSM（READ/WRITE_LOOKUP） | miss && dirty eviction && !wb_full |
| pop（wb_rptr++）  | WB FSM（WB_DRAIN_RESP）      | mem_bvalid && wb_drain_cnt==LAST |

Push 和 Pop 由不同 FSM 在不同状态下完成，不会发生同周期冲突。

### 8.5.6 读路径

```verilog
// addr[2] 选择 64-bit word 中的 32-bit 半字
assign cpu_rdata = miss_addr_reg[2]
                   ? data_ram[r_hit_way][{r_index, r_word}][63:32]
                   : data_ram[r_hit_way][{r_index, r_word}][31:0];
```

**ack 时机**：`READ_LOOKUP && r_cache_hit`（1 pipeline cycle）

### 8.5.7 写路径（Write-Back）

#### 写命中（WRITE_LOOKUP hit）

在 WRITE_LOOKUP 的同一 cycle 内：
1. 按 `write_addr_reg[2]` 选择 64-bit word 的高/低 32-bit
2. 按 `write_strb_reg` 逐字节更新（read-modify-write 组合逻辑 `wr_merged`）
3. `dirty_array[w_hit_way][w_index] <= 1'b1`
4. 立即 assert `cpu_ack`（无 AXI 事务）

#### 写未命中（Write-Allocate）

1. WRITE_LOOKUP miss → 若有脏行驱逐，push WB FIFO，然后 → REFILL_REQ
2. Refill 完成后返回 WRITE_LOOKUP，此时必定 hit
3. 执行写命中流程（更新 cache，标记 Dirty，ack）

---

## 8.6 性能分析（仿真实测）

**仿真环境**：Verilator，axi_memory.sv（128-bit AXI，Posted Write）

**DCache 配置**：4KB / 2-way / 16B line（128 sets），Write Buffer 8 entry

**备注**：`[SIM]` 行为完整仿真周期（含系统初始化），benchmark 内层 `cycles=` 行为应用负载净值。

### 8.6.1 microbench 实测结果

| bench | 说明 | cycles（净） | IPC（净） | icache_stall | dcache_stall |
|-------|------|-------------|-----------|--------------|--------------|
| fib   | Fibonacci 递归 | 2,193,449 | 0.21 | 941,329 | 685,062 |
| queen | N 皇后回溯 | 470,213 | 0.25 | 134,927 | 175,279 |
| sieve | 素数筛 | 43,424 | 0.26 | 16,439 | 13,456 |
| md5   | MD5 摘要 | 40,346 | 0.25 | 13,252 | 15,280 |
| bf    | Brainf**k 解释器 | 3,866,318 | 0.28 | 1,221,789 | 1,248,674 |
| 15pz  | A* 15-puzzle | 23,175,927 | 0.24 | 5,705,583 | 10,258,342 |
| dinic | Dinic 最大流 | 184,886 | 0.20 | 72,774 | 71,708 |

### 8.6.2 IPC 瓶颈分析

当前 IPC 在 0.20 ~ 0.28，主要损失来源：

| 原因 | 影响场景 | 说明 |
|------|----------|------|
| **ICache miss** | fib（icache_stall 占比 43%） | 递归调用导致指令工作集较大 |
| **DCache miss（refill）** | 15pz、dinic（dcache_stall 占比 44%+） | 随机访问，空间局部性低 |
| Load-use hazard | 所有 bench | LW 后立即使用需 stall 1 cycle |
| 分支预测惩罚 | queen（ctrl_flush 可见） | 静态不预测，taken branch 冲刷 2 条 |

**Write Buffer 效果**：双 FSM 实现后，脏行驱逐（WB push）立即发起 Refill，AXI 写通道并行 drain，消除了单 FSM 时 WB drain 占用 IDLE 状态导致的 CPU 请求延迟。

---

## 8.7 缓存参数调优指南

### 8.7.1 参数配置方式

通过 Makefile 编译时参数传入（DCache 专用参数）：

```bash
# 示例：DCache 8KB 4路组相联，32B cacheline
make compile CPU_DCACHE_WAYS=4 CPU_DCACHE_LINE=32

# 仅关闭 DCache
make compile CPU_ENABLE_DCACHE=0
```

### 8.7.2 各参数效果分析

**组相联度（WAYS）**：
- 2-way 相较 1-way 可减少 conflict miss，对哈希表/链表访问有改善
- 代价：tag 比较需多一路；4KB 2-way 共 128 sets，tag 增加 1 bit

**Cacheline 大小（LINE_SIZE）**：
- 当前 16B = 1 次 128-bit AXI 传输，miss penalty 最小
- 增大可利用空间局部性，但增加无效 refill（对随机访问如 dinic 不利）
- 必须为 128-bit（16B）的整数倍

**WB_DEPTH（固定 8）**：
- 8 entry 在所有 benchmark 中均未出现 WB full 阻塞（dcache_stall 主要来自 refill）
- 如需调整，修改 `dcache.sv` 中的 `localparam int WB_DEPTH`

### 8.7.3 推荐配置

| 场景 | CACHE_SIZE | WAYS | LINE_SIZE | 说明 |
|------|-----------|------|-----------|------|
| 默认（平衡） | 4096 | 2 | 16 | miss penalty 低，2-way 减少 conflict |
| 顺序访问优化 | 4096 | 2 | 32 | 顺序访问命中率更高，增加 miss penalty |
| 大工作集优化 | 8192 | 2 | 16 | 增加容量降低 miss rate（15pz/dinic） |

---

## 8.8 文件清单

| 文件 | 说明 |
|------|------|
| `rtl/cache/icache.sv` | 参数化 ICache（128-bit AXI，只读） |
| `rtl/cache/dcache.sv` | 参数化 DCache（128-bit AXI，双 FSM，Write-Back + WB） |
| `rtl/core/riscv32i_cpu.sv` | 顶层：DCache/ICache 独立参数实例化、MMIO bypass 桥、AXI MUX |
| `testbench/axi_memory.sv` | 128-bit AXI 内存模型（独立读写队列，Posted Write） |
| `sim/verilator/Makefile` | 支持 `CPU_DCACHE_WAYS` / `CPU_DCACHE_LINE` 编译时参数 |

---

[← 顶层架构](./03_top_architecture.md) | [← 流水线冒险处理](./06_hazard_handling.md)
