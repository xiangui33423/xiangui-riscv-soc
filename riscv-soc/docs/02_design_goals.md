# 第2章 设计目标

## 2.1 总体目标

本RISC-V 32I处理器核心的设计目标是实现一个**功能完整、性能适中、资源高效**的处理器核心，采用参数化设计方法，支持灵活配置，在教学价值、实用性和可实现性之间取得良好平衡。

### 2.1.1 核心原则
- **正确性优先**: 确保指令集完全符合RISC-V规范
- **清晰性**: 架构清晰，便于理解和验证
- **效率**: 在面积和性能间取得平衡
- **可配置性**: 参数化设计，灵活适配不同需求
- **可移植性**: 支持FPGA和ASIC实现

## 2.2 功能目标

### 2.2.1 指令集兼容性

**目标**: 完全兼容RV32I基础指令集

- ✓ 支持全部40条RV32I指令
- ✓ 通过RISC-V官方一致性测试 (riscv-tests)
- ✓ 指令功能覆盖率 = 100%

**验证标准**:
```
- 算术逻辑指令: 10条 (ADD, SUB, AND, OR, XOR, SLL, SRL, SRA, SLT, SLTU)
- 立即数指令: 9条 (ADDI, ANDI, ORI, XORI, SLTI, SLTIU, SLLI, SRLI, SRAI)
- Load指令: 5条 (LB, LH, LW, LBU, LHU)
- Store指令: 3条 (SB, SH, SW)
- 分支指令: 6条 (BEQ, BNE, BLT, BGE, BLTU, BGEU)
- 跳转指令: 2条 (JAL, JALR)
- 上位立即数: 2条 (LUI, AUIPC)
- 系统指令: 2条 (ECALL, EBREAK)
- 其他: 1条 (FENCE)
```

### 2.2.2 系统调用和异常支持

**ECALL/EBREAK支持**:
- [x] ECALL指令 (环境调用)
- [x] EBREAK指令 (断点)
- [x] 异常信号输出 (供外部处理)

**基础异常检测**:
- [x] 指令地址未对齐检测
- [x] 非法指令检测
- [x] Load地址未对齐检测
- [x] Store地址未对齐检测

**说明**:
本设计不实现完整的特权模式和异常处理器，仅检测异常并通过信号输出。外部系统可以根据这些信号进行相应处理。

### 2.2.3 AXI4-Lite总线接口

**标准**: 遵循ARM AMBA AXI4-Lite协议规范

**接口特性**:
- 指令总线和数据总线分离（双端口）
- 32位地址总线
- **Cache 内存侧 128-bit 数据总线**（ICache / DCache 均采用）
- CPU 侧接口保持 32-bit req/ack 握手
- 读写通道独立
- 支持 OKAY 和 SLVERR 响应

**AXI4-Lite 通道**:
```
指令总线 / ICache 内存侧 (只读, 128-bit):
  - AR (Address Read): araddr, arvalid, arready, arprot
  - R (Read Data):     rdata[127:0], rresp, rvalid, rready

数据总线 / DCache 内存侧 (读写, 128-bit):
  - AR (Address Read): araddr, arvalid, arready, arprot
  - R (Read Data):     rdata[127:0], rresp, rvalid, rready
  - AW (Address Write): awaddr, awvalid, awready, awprot
  - W (Write Data):    wdata[127:0], wstrb[15:0], wvalid, wready
  - B (Write Response): bresp, bvalid, bready
```

### 2.2.4 调试支持

**基础调试功能**:
- 程序计数器(PC)观测
- 寄存器读取
- 内存读取

**可选调试功能** (参数化使能):
- JTAG接口
- 断点支持
- 单步执行

## 2.3 性能目标

### 2.3.1 CPI (每指令周期数)

**目标CPI**: 1.2 - 1.5

详细分析:
```
理想情况 (无冒险):
  CPI = 1.0

实际情况 (考虑冒险):
  - Load-Use冒险: +0.03
  - 分支预测失败: +0.15
  - AXI总线等待: +0.05
  实际CPI ≈ 1.23
```

**性能基准**:
- CoreMark: 目标 > 2.0 CoreMark/MHz
- Dhrystone: 目标 > 1.0 DMIPS/MHz

### 2.3.2 工作频率

**FPGA实现目标**:
```
Xilinx 7系列 (Artix-7, Kintex-7):
  - 目标频率: 100 MHz
  - 最小频率: 50 MHz
  - 期望频率: 80-100 MHz

Xilinx UltraScale+:
  - 目标频率: 150 MHz
  - 期望频率: 120-150 MHz
```

**ASIC实现目标**:
```
28nm工艺:
  - 目标频率: 500 MHz
  - 期望频率: 300-500 MHz

40nm工艺:
  - 目标频率: 300 MHz
  - 期望频率: 200-300 MHz
```

### 2.3.3 AXI总线性能

**带宽需求**:
```
指令带宽: 100 MHz × 4 bytes × 0.8 = 320 MB/s (考虑CPI)
数据带宽: 约30-40 MB/s (假设30%为访存指令)
峰值总带宽: 约400 MB/s
```

**延迟要求**:
```
AXI读延迟: 1-10个周期可接受
AXI写延迟: 1-5个周期可接受
突发访问: 不支持(AXI4-Lite单次传输)
```

**吞吐量**:
```
IPC (Instructions Per Cycle) = 1/CPI ≈ 0.8

在100 MHz频率下:
  MIPS = 100 MHz × 0.8 = 80 MIPS
```

## 2.5 参数化设计目标

### 2.5.1 核心参数

```verilog
// ============================================
// 基础架构参数
// ============================================
parameter XLEN = 32;                    // 数据宽度(固定32位)
parameter ILEN = 32;                    // 指令宽度(固定32位)
parameter ADDR_WIDTH = 32;              // 地址宽度(可配置32/30/28位)
parameter REG_NUM = 32;                 // 寄存器数量(固定32个)

// ============================================
// AXI4-Lite总线接口参数
// ============================================
parameter AXI_ADDR_WIDTH = 32;          // AXI地址宽度
parameter AXI_DATA_WIDTH = 32;          // AXI数据宽度(固定32位)
parameter AXI_PROT_WIDTH = 3;           // AXI保护信号宽度
parameter AXI_STRB_WIDTH = 4;           // AXI字节选通宽度(32/8=4)

// ============================================
// 性能优化参数
// ============================================
parameter ENABLE_FORWARDING = 1;        // 数据前递使能
                                        // 0: 禁用 (面积优先)
                                        // 1: 使能 (性能优先)

parameter ENABLE_BRANCH_PREDICT = 1;    // 分支预测使能（已实现）
                                        // 0: 禁用
                                        // 1: 使能

parameter BRANCH_PREDICT_TYPE = "BTB";  // 分支预测器类型（已实现）
                                        // "STATIC": 静态预测(总是不跳转)
                                        // "BTB": BTB + 2-bit 饱和计数器动态预测

parameter BTB_SIZE = 16;                // 分支目标缓冲区条目数

// ============================================
// Cache参数
// ============================================
parameter ICACHE_ENABLE = 1;            // 指令Cache使能（已实现）
                                        // 0: 禁用 (直接AXI访问)
                                        // 1: 使能

parameter DCACHE_ENABLE = 1;            // 数据Cache使能（已实现）
                                        // 0: 禁用
                                        // 1: 使能

parameter ICACHE_SIZE = 4096;           // I-Cache大小(字节)，默认 4KB
parameter DCACHE_SIZE = 4096;           // D-Cache大小(字节)，默认 4KB

parameter ICACHE_LINE_SIZE = 32;        // I-Cache行大小(字节)，默认 32B
parameter DCACHE_LINE_SIZE = 16;        // D-Cache行大小(字节)，默认 16B
                                        // （128-bit AXI，1次传输即覆盖一行）

parameter ICACHE_WAYS = 1;              // I-Cache路数，默认直接映射
parameter DCACHE_WAYS = 2;              // D-Cache路数，默认 2-way 组相联（已实现）

// D-Cache Write Buffer（已实现，固定深度）
// WB_DEPTH = 8  // 8-entry FIFO，支持 Refill 与脏行回写并行

// ============================================
// 功能配置参数
// ============================================
parameter ENABLE_MISALIGN_TRAP = 1;     // 未对齐异常使能
                                        // 0: 硬件处理未对齐访问
                                        // 1: 触发异常信号

parameter ENABLE_DEBUG = 0;             // 调试接口使能
                                        // 0: 无调试接口
                                        // 1: 包含调试模块

parameter ENABLE_M_EXT = 0;             // M扩展(乘除法)使能
                                        // 0: 不支持
                                        // 1: 支持 (未来扩展)

parameter ENABLE_CYCLE_COUNTER = 0;     // 周期计数器使能
                                        // 0: 不支持
                                        // 1: 支持cycle/instret计数

// ============================================
// Reset配置参数
// ============================================
parameter RESET_VECTOR = 32'h0000_0000; // 复位向量地址

// ============================================
// 时序优化参数
// ============================================
parameter ENABLE_PIPELINE_REGS = 1;     // 额外流水线寄存器
                                        // 0: 最少寄存器
                                        // 1: 增加寄存器改善时序

parameter ENABLE_CLOCK_GATING = 0;      // 时钟门控使能
                                        // 0: 禁用
                                        // 1: 自动门控空闲模块
```

---

[← 上一章: 概述](./01_overview.md) | [下一章: 顶层架构 →](./03_top_architecture.md)
