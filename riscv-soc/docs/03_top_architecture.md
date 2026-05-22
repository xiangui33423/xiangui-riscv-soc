# 第3章 顶层架构

## 3.1 整体架构概述

本RISC-V 32I处理器采用经典的五级流水线架构，结合哈佛架构的指令和数据分离设计，通过 AXI4-Lite **64-bit** 总线接口与外部存储器系统交互。指令侧和数据侧各自配备参数化缓存（ICache / DCache），数据侧还内置 MMIO 旁路桥，将外设访问完全绕开 DCache。

### 3.1.1 架构框图

```
┌─────────────────────────────────────────────────────────────────────┐
│                     RISC-V 32I CPU Core                              │
│                                                                       │
│  ┌──────┐    ┌──────┐    ┌──────┐    ┌──────┐    ┌──────┐          │
│  │  IF  │───>│  ID  │───>│  EX  │───>│ MEM  │───>│  WB  │          │
│  └──┬───┘    └──┬───┘    └──┬───┘    └──┬───┘    └──┬───┘          │
│     │           │  早期跳转  │           │           │               │
│     │<──────────┘(JAL/JALR) │           │           │               │
│     │                       └───────────┴───────────┘               │
│     │                               │                                │
│     │                          ┌────▼─────┐                         │
│     │                          │Forwarding│                         │
│     │                          │  Unit    │                         │
│     │                          └──────────┘                          │
│     │           │                                                    │
│     │           └────────────> ┌──────────┐                         │
│     │                          │  Hazard  │                         │
│     └─────────────────────────>│ Detection│                         │
│                                └──────────┘                         │
│                                                                       │
│  ┌──────────┐  ┌──────────────────────────┐                         │
│  │ Register │  │ Exception Outputs        │                         │
│  │   File   │  │(inst_addr_misaligned,    │                         │
│  │(多级前递) │  │ illegal_inst, ecall, ...) │                        │
│  └──────────┘  └──────────────────────────┘                         │
│                                                                       │
│  ┌─────────────────┐          ┌───────────────────────────────────┐ │
│  │  req/ack (32b)  │          │         req/ack (32b)             │ │
│  │                 │          │                                   │ │
│  │   ┌─────────┐   │          │  ┌──────────┐  ┌──────────────┐  │ │
│  │   │ ICache  │   │          │  │  DCache  │  │ MMIO Bypass  │  │ │
│  │   │ 4KB 1W  │   │          │  │ 4KB 1W   │  │   Bridge     │  │ │
│  │   │ 32B line│   │          │  │ 32B line │  │(0x60xx_xxxx) │  │ │
│  │   └────┬────┘   │          │  └────┬─────┘  └──────┬───────┘  │ │
│  └────────┼────────┘          └───────┼────────────────┼──────────┘ │
│           │                           │ AXI MUX        │            │
└───────────┼───────────────────────────┼────────────────┼────────────┘
            │                           └────────┬───────┘
            │  i_axi (64-bit)                    │  d_axi (64-bit)
            ▼                                    ▼
     ┌─────────────┐                    ┌─────────────────────────┐
     │  Instr Mem  │                    │  Data Mem / UART / Timer│
     │  (AXI4-Lite)│                    │       (AXI4-Lite)       │
     └─────────────┘                    └─────────────────────────┘
```

### 3.1.2 主要模块说明

| 模块名称 | 文件 | 功能描述 |
|---------|------|---------|
| IF Stage | `rtl/core/if_stage.sv` | 取指，维护PC，含 Skid Buffer（1条指令缓冲）处理 ID stall 时的响应保存 |
| ID Stage | `rtl/core/id_stage.sv` | 译码，读寄存器，JAL/JALR 早期跳转 |
| EX Stage | `rtl/core/ex_stage.sv` | ALU、分支判断、跳转目标计算 |
| MEM Stage | `rtl/core/mem_stage.sv` | Load/Store，对齐检查，req/ack 接口 |
| WB Stage | `rtl/core/wb_stage.sv` | 写回寄存器 |
| ICache | `rtl/cache/icache.sv` | 参数化指令缓存，64-bit AXI，write-only，refill 4×64-bit |
| DCache | `rtl/cache/dcache.sv` | 参数化数据缓存，Write-Through，No-Allocate on Write Miss |
| MMIO Bypass | `rtl/core/riscv32i_cpu.sv` | 0x60xx_xxxx 地址直通 AXI，绕开 DCache |
| Hazard Detection | `rtl/core/hazard_detection_unit.sv` | load-use stall，分支/跳转 flush |
| Forwarding Unit | `rtl/core/forwarding_unit.sv` | EX/MEM、MEM/WB 数据前递 |
| Register File | `rtl/core/register_file.sv` | 32×32b，ID/EX、EX/MEM 内部前递 |

## 3.2 流水线结构

### 3.2.1 五级流水线说明

```
时钟周期:  1      2      3      4      5      6      7
指令1:    IF  |  ID  |  EX  |  MEM |  WB  |
指令2:         |  IF  |  ID  |  EX  |  MEM |  WB  |
指令3:              |  IF  |  ID  |  EX  |  MEM |  WB  |
```

**各级功能**：
1. **IF**：req/ack 方式向 ICache 发起取指，Skid Buffer 保存 ID stall 期间到达的响应
2. **ID**：译码，读寄存器；JAL/JALR 在此阶段完成跳转目标计算（Early Jump）
3. **EX**：ALU 运算，分支条件判断，转发选择
4. **MEM**：Load/Store 通过 req/ack 接口访问 DCache（或 MMIO bypass）
5. **WB**：写回目标寄存器

### 3.2.2 Skid Buffer（IF 阶段）

IF stage 内置 1 条指令的 skid buffer，解决以下问题：当 ICache 命中返回数据（1 cycle 延迟），而 ID 阶段同时因 load-use hazard 产生 `stall_id`，该周期的响应需暂存。

- 无 skid buffer：响应丢失，需重新发 fetch（多 1 cycle）
- 有 skid buffer：响应暂存，ID 解除 stall 后直接从 skid 取，零额外损失

与 ICache 共同保证 IF-ICache 之间始终最多只有 1 条 in-flight 请求。

### 3.2.3 流水线寄存器

每两个流水级之间插入流水线寄存器：

**IF/ID 寄存器**：
```verilog
logic [31:0] if_id_pc;          // PC值
logic [31:0] if_id_pc_plus_4;   // PC+4
logic [31:0] if_id_inst;        // 指令
logic        if_id_valid;       // 有效位
```

**ID/EX 寄存器**：
```verilog
logic [31:0] id_ex_pc, id_ex_pc_plus_4;
logic [31:0] id_ex_rs1_data, id_ex_rs2_data;
logic [31:0] id_ex_imm;
logic [4:0]  id_ex_rs1_addr, id_ex_rs2_addr, id_ex_rd_addr;
logic [3:0]  id_ex_alu_op;
logic        id_ex_alu_src, id_ex_mem_read, id_ex_mem_write;
logic [2:0]  id_ex_mem_size;
logic        id_ex_mem_unsigned, id_ex_reg_write;
logic [1:0]  id_ex_reg_src;
logic        id_ex_branch, id_ex_jump, id_ex_ecall, id_ex_ebreak;
logic        id_ex_valid;
```

**EX/MEM 寄存器**：
```verilog
logic [31:0] ex_mem_alu_result, ex_mem_pc_plus_4, ex_mem_rs2_data;
logic [4:0]  ex_mem_rd_addr;
logic        ex_mem_mem_read, ex_mem_mem_write;
logic [2:0]  ex_mem_mem_size;
logic        ex_mem_mem_unsigned, ex_mem_reg_write;
logic [1:0]  ex_mem_reg_src;
logic        ex_mem_valid;
```

**MEM/WB 寄存器**：
```verilog
logic [31:0] mem_wb_alu_result, mem_wb_mem_data, mem_wb_pc_plus_4;
logic [4:0]  mem_wb_rd_addr;
logic        mem_wb_reg_write;
logic [1:0]  mem_wb_reg_src;
logic        mem_wb_valid;
```

## 3.3 缓存子系统

### 3.3.1 ICache

| 参数 | 默认值 | 说明 |
|------|--------|------|
| CACHE_SIZE | 4096 B | 总容量 |
| WAYS | 1 | 直接映射 |
| LINE_SIZE | 32 B | 缓存行大小 |

**地址分解（默认参数）**：
```
[31:12] TAG (20b) | [11:5] INDEX (7b) | [4:3] WORD_OFFSET (2b) | [2] half | [1:0] byte
```

**内部数据存储**：`logic [63:0] data_array [WAYS][NUM_SETS][WORDS_PER_LINE]`
每 cacheline = 4 个 64-bit word = 32 字节

**Refill 流程**：
1. IDLE → READ_LOOKUP（命中则 `cpu_ack`）
2. 未命中 → REFILL_REQ × 4 → REFILL_DATA × 4（共 4 次 64-bit AXI 传输）
3. 最后一拍写 tag/valid → 返回 READ_LOOKUP
4. `cpu_rdata = data_array[hit_way][req_index][req_word][addr[2]*32 +: 32]`

**命中延迟**：1 个 pipeline cycle（IDLE→READ_LOOKUP 状态在下一时钟返回）

### 3.3.2 DCache

同 ICache 参数体系，额外支持写通道：

| 策略 | 说明 |
|------|------|
| Write-Through | 每次写都直接写内存 |
| No-Allocate on Write Miss | 写未命中不填行，直接写内存 |

**读命中**：READ_LOOKUP，1 cycle，`cpu_rdata` 选 addr[2] 半字
**读未命中**：4 次 AXI refill，然后 READ_LOOKUP 命中
**写（任何情况）**：WRITE_LOOKUP → WRITE_MEM_ADDR/DATA/RESP（AXI write），写命中时同步更新 cache
**写命中更新**：按 `write_addr_reg[2]` 选择 64-bit word 的高/低 32-bit，按 strobe 逐字节更新

### 3.3.3 MMIO 旁路（DCache 模式）

地址范围 `0x60xx_xxxx`（UART: 0x6000_xxxx，Timer: 0x6004_xxxx）触发旁路：

```
mem_d_req ──► mmio_sel? ──► YES ──► BP_* 状态机 ──► d_axi（exact addr）
                        └──► NO  ──► DCache  ──────► d_axi（8B aligned addr）
```

旁路桥特性：
- 使用原始地址（非 8 字节对齐）
- 读数据取自 `d_axi_rdata[31:0]`，写数据放到 `[31:0]`，strobe 放 `[3:0]`
- AXI MUX 根据 `mmio_sel` 选择 bypass bridge 或 DCache 的输出

无 DCache 模式（`ENABLE_DCACHE=0`）同样区分 MMIO 和普通访问，直接桥接到 AXI。

## 3.4 数据通路

### 3.4.1 寄存器堆

- 32 × 32-bit 通用寄存器（x0 硬连线为 0）
- 2 读端口 + 1 写端口
- 内部三级前递：ID/EX（最高优先）、EX/MEM、WB

**前递优先级**（从高到低）：ID/EX → WB 写入 → EX/MEM → 寄存器数组

### 3.4.2 ALU

```verilog
ADD/SUB/AND/OR/XOR/SLL/SRL/SRA/SLT/SLTU   // 算术、移位、比较
EQ/NE/LT/GE/LTU/GEU                        // 分支条件判断
```

### 3.4.3 立即数生成

5 种立即数格式（I/S/B/U/J），所有格式进行符号扩展。

## 3.5 控制通路

### 3.5.1 冒险检测单元

| 冒险类型 | 检测条件 | 处理 |
|---------|---------|------|
| Load-use | EX 阶段是 load，且目标寄存器等于 ID 的 rs1/rs2 | stall IF/ID 1 cycle，flush EX |
| mem_busy | MEM 阶段访存未完成 | stall 全流水线 |
| Branch taken | EX 阶段条件跳转成立 | flush IF/ID/EX |
| JAL/JALR（早期） | ID 阶段解码完成 | flush IF 1 cycle |
| JALR data hazard | rs1 在 EX/MEM 中还未写回 | stall 等待 |

### 3.5.2 数据前递单元

EX 阶段双路前递（forward_a / forward_b）：
- `2'b10`：从 EX/MEM 阶段前递
- `2'b01`：从 MEM/WB 阶段前递
- `2'b00`：使用 ID/EX 寄存器值

### 3.5.3 Load Completing Stall（附加 1 cycle）

Load 完成时若依赖指令在 ID 阶段（`load_completing_stall`），额外 stall MEM/WB 1 cycle，确保 EX 阶段能从 MEM/WB 前递到加载值，避免前递窗口消失。

## 3.6 AXI4-Lite 总线接口（64-bit）

两条独立 AXI4-Lite 总线，数据宽度均为 **64-bit**：

### 3.6.1 指令 AXI 接口（只读）

```verilog
output logic [31:0] i_axi_araddr;   // 读地址（8字节对齐）
output logic [2:0]  i_axi_arprot;
output logic        i_axi_arvalid;
input  logic        i_axi_arready;
input  logic [63:0] i_axi_rdata;    // 64-bit 读数据
input  logic [1:0]  i_axi_rresp;
input  logic        i_axi_rvalid;
output logic        i_axi_rready;
```

### 3.6.2 数据 AXI 接口（读写）

```verilog
// 读通道
output logic [31:0] d_axi_araddr;
input  logic [63:0] d_axi_rdata;    // 64-bit
// 写通道
output logic [31:0] d_axi_awaddr;
output logic [63:0] d_axi_wdata;    // 64-bit
output logic [7:0]  d_axi_wstrb;    // 8-bit byte enable
// 写响应通道
input  logic [1:0]  d_axi_bresp;
input  logic        d_axi_bvalid;
output logic        d_axi_bready;
```

**地址对齐规则**：
- Cache/普通访存：地址必须 8 字节对齐（`addr[2:0] = 3'b000`）
- MMIO bypass：使用原始地址（无对齐要求）

## 3.7 异常检测

| 异常类型 | 检测位置 | 信号名 |
|---------|---------|--------|
| 指令地址未对齐 | IF Stage | `inst_addr_misaligned` |
| 非法指令 | ID Stage | `illegal_inst` |
| ECALL | EX Stage | `ecall_exception` |
| EBREAK | EX Stage | `ebreak_exception` |
| Load 地址未对齐 | MEM Stage | `load_addr_misaligned` |
| Store 地址未对齐 | MEM Stage | `store_addr_misaligned` |

异常信号输出到 CPU 外部，由外部系统处理；本核心不实现 Trap Handler。

## 3.8 顶层模块接口

```verilog
module riscv32i_cpu #(
    parameter XLEN                = 32,
    parameter ILEN                = 32,
    parameter ADDR_WIDTH          = 32,
    parameter AXI_ADDR_WIDTH      = 32,
    parameter AXI_DATA_WIDTH      = 32,   // 注：实际 AXI 总线固定 64-bit
    parameter ENABLE_FORWARDING   = 1,
    parameter ENABLE_MISALIGN_TRAP= 1,
    parameter RESET_VECTOR        = 32'h0000_0000,
    // Cache 参数
    parameter ENABLE_ICACHE       = 1,
    parameter ENABLE_DCACHE       = 1,
    parameter CACHE_SIZE          = 4096,  // bytes per cache
    parameter CACHE_WAYS          = 1,     // 路数
    parameter CACHE_LINE          = 32     // cacheline 字节数
) (
    input  logic        clk, rst_n,

    // 指令 AXI4-Lite（只读，64-bit data）
    output logic [31:0] i_axi_araddr,
    output logic [2:0]  i_axi_arprot,
    output logic        i_axi_arvalid,
    input  logic        i_axi_arready,
    input  logic [63:0] i_axi_rdata,
    input  logic [1:0]  i_axi_rresp,
    input  logic        i_axi_rvalid,
    output logic        i_axi_rready,

    // 数据 AXI4-Lite（读写，64-bit data）
    output logic [31:0] d_axi_araddr,
    output logic [2:0]  d_axi_arprot,
    output logic        d_axi_arvalid,
    input  logic        d_axi_arready,
    input  logic [63:0] d_axi_rdata,
    input  logic [1:0]  d_axi_rresp,
    input  logic        d_axi_rvalid,
    output logic        d_axi_rready,
    output logic [31:0] d_axi_awaddr,
    output logic [2:0]  d_axi_awprot,
    output logic        d_axi_awvalid,
    input  logic        d_axi_awready,
    output logic [63:0] d_axi_wdata,
    output logic [7:0]  d_axi_wstrb,
    output logic        d_axi_wvalid,
    input  logic        d_axi_wready,
    input  logic [1:0]  d_axi_bresp,
    input  logic        d_axi_bvalid,
    output logic        d_axi_bready,

    // 异常信号
    output logic inst_addr_misaligned, illegal_inst,
    output logic load_addr_misaligned, store_addr_misaligned,
    output logic ecall_exception, ebreak_exception,

    // 调试接口
    output logic [31:0] debug_pc, debug_inst,

    // 性能计数
    output logic wb_inst_commit   // 每条指令提交时高 1 cycle
);
```

---

[← 上一章: 设计目标](./02_design_goals.md) | [下一章: 五级流水线详细设计 →](./04_pipeline_design.md) | [缓存子系统 →](./08_cache_design.md)
