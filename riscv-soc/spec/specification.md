# RISC-V 32I 五级流水线CPU规格说明书

**版本**: v1.2
**日期**: 2026-02-17
**状态**: Draft

---

## 1. 概述

### 1.1 产品描述

本文档定义了一个基于RISC-V RV32I指令集的32位处理器核心规格。该处理器采用五级流水线架构，通过AXI4-Lite总线接口与外部存储系统交互，适用于嵌入式系统、教学实验和SoC集成。

### 1.2 符合标准

- RISC-V Instruction Set Manual, Volume I: Unprivileged ISA (Version 20191213)
- ARM AMBA AXI4-Lite Protocol Specification

### 1.3 主要特性

- 32位RISC-V RV32I指令集（40条指令）
- 五级流水线 (IF-ID-EX-MEM-WB)
- ID阶段早期跳转（JAL/JALR仅1周期惩罚）
- 数据前递机制（含寄存器堆三级内部前递）
- 全流水线AXI4-Lite指令接口（地址FIFO + Skid Buffer）
- 参数化指令/数据缓存（ICache、DCache）
  - ICache：只读，Read-Only 策略
  - DCache：读写，Write-Back + Write-Allocate + Write Buffer（异步脏行回写）
- 哈佛架构（指令/数据分离）
- AXI4-Lite总线接口（64-bit 内部缓存接口，32-bit CPU-侧接口）
- 参数化设计

---

## 2. 功能规格

### 2.1 指令集架构

#### 2.1.1 支持的指令

**总计**: 40条指令

| 类别 | 指令 | 数量 |
|-----|------|------|
| 算术逻辑 | ADD, SUB, AND, OR, XOR, SLL, SRL, SRA, SLT, SLTU | 10 |
| 立即数运算 | ADDI, ANDI, ORI, XORI, SLTI, SLTIU, SLLI, SRLI, SRAI | 9 |
| Load | LB, LH, LW, LBU, LHU | 5 |
| Store | SB, SH, SW | 3 |
| 分支 | BEQ, BNE, BLT, BGE, BLTU, BGEU | 6 |
| 跳转 | JAL, JALR | 2 |
| 上位立即数 | LUI, AUIPC | 2 |
| 系统 | ECALL, EBREAK | 2 |
| 其他 | FENCE | 1 |

#### 2.1.2 不支持的扩展

- M扩展 (乘除法)
- A扩展 (原子操作)
- F/D扩展 (浮点)
- C扩展 (压缩指令)
- Zicsr扩展 (CSR指令)
- 特权模式切换

### 2.2 寄存器

#### 2.2.1 通用寄存器

- **数量**: 32个 (x0-x31)
- **宽度**: 32位
- **x0**: 硬连线为0，写入无效
- **读端口**: 2个（含组合逻辑内部前递）
- **写端口**: 1个
- **内部前递**: 三级（ID/EX阶段 > WB写入 > EX/MEM阶段），避免大多数结构冒险停顿

#### 2.2.2 程序计数器

- **宽度**: 32位
- **对齐**: 4字节
- **复位值**: 参数化配置 (默认0x00000000)

### 2.3 存储器访问

#### 2.3.1 地址空间

- **地址宽度**: 32位
- **寻址范围**: 4GB (0x00000000 - 0xFFFFFFFF)
- **架构**: 哈佛架构（指令/数据分离）

#### 2.3.2 访存粒度

| 类型 | 大小 | 对齐要求 |
|-----|------|---------|
| Byte | 8位 | 无 |
| Half-word | 16位 | 2字节对齐 |
| Word | 32位 | 4字节对齐 |

#### 2.3.3 字节序

- **大小端**: 小端 (Little-Endian)

### 2.4 缓存子系统

#### 2.4.1 指令缓存（ICache）

- **策略**: Read-Only（只读，无写）
- **大小**: 参数化（默认 4KB）
- **行宽**: 参数化（默认 32B）
- **组相联**: 参数化（默认 1-way）
- **填充粒度**: 完整 cacheline（64-bit AXI 总线需 4 次 beat）

#### 2.4.2 数据缓存（DCache）

- **策略**: Write-Back + Write-Allocate + Write Buffer
  - 读命中：cache 返回数据，无 AXI 事务
  - 读未命中：Refill 整条 cacheline，再返回所需字
  - 写命中：仅更新 cache（标记 Dirty），无 AXI 事务，立即 ack CPU
  - 写未命中：Allocate（Refill），再写 cache（标记 Dirty），ack CPU
  - 脏行驱逐：推入 Write Buffer，立即开始 Refill（无阻塞）；Write Buffer 异步回写脏行到内存
- **大小**: 参数化（默认 4KB）
- **行宽**: 参数化（默认 32B）
- **组相联**: 参数化（默认 1-way）
- **Write Buffer 深度**: 参数化（默认 4 entry）

#### 2.4.3 AXI 接口

- **指令接口** (`i_axi_*`): 只读，32-bit 数据宽度（CPU侧）
- **数据接口** (`d_axi_*`): 读写，32-bit 数据宽度（CPU侧）
- **内部 cache 接口**: 64-bit AXI4-Lite（效率优化：减少 beat 数）

### 2.5 分支预测单元 (Branch Target Buffer, BTB)

#### 2.5.1 BTB 参数

```verilog
parameter int BTB_ENTRIES    = 16;       // BTB 条目数（可配置）
parameter int BTB_ADDR_BITS  = 4;        // 索引位宽 (log2(16) = 4)
localparam int BTB_TAG_BITS  = 28;       // PC[31:4] 作为 tag
```

#### 2.5.2 BTB 条目结构

| 字段 | 宽度 | 说明 |
|------|------|------|
| valid | 1 bit | 条目有效位 |
| tag | 28 bits | PC[31:4]，用于匹配分支地址 |
| target | 32 bits | 分支目标地址 |
| pred | 2 bits | 2-bit 饱和计数器（预测状态） |

**预测状态编码**：
- `2'b11`: Strongly Taken（强预测为跳转）
- `2'b10`: Weakly Taken（弱预测为跳转）
- `2'b01`: Weakly Not Taken（弱预测为不跳转）
- `2'b00`: Strongly Not Taken（强预测为不跳转）

#### 2.5.3 预测流程

**IF 阶段（预测）**：
1. 用 PC[3:0] 索引 BTB
2. 检查 valid 和 tag 匹配
3. 若命中且 pred[1]=1 → 预测跳转，PC = target
4. 否则 → 预测顺序，PC = PC + 4

**EX 阶段（验证与更新）**：
1. 计算实际分支结果和目标
2. 若与预测不符 → 冲刷流水线（1周期惩罚）
3. 更新 BTB 的预测状态和目标地址

### 2.6 异常处理

#### 2.6.1 支持的异常

| 异常 | 检测阶段 | 输出信号 |
|-----|---------|---------|
| 指令地址未对齐 | IF | inst_addr_misaligned |
| 非法指令 | ID | illegal_inst |
| ECALL | EX | ecall_exception |
| EBREAK | EX | ebreak_exception |
| Load地址未对齐 | MEM | load_addr_misaligned |
| Store地址未对齐 | MEM | store_addr_misaligned |

#### 2.6.2 异常处理方式

- 异常信号输出到CPU外部
- 不包含内部异常处理器
- 由外部系统决定处理方式

---

## 3. 性能规格

### 3.1 时序参数

#### 3.1.1 无分支预测（基准）

| 参数 | 最小值 | 典型值 | 最大值 | 单位 |
|-----|-------|-------|-------|------|
| 工作频率 (FPGA) | 50 | 100 | 150 | MHz |
| 工作频率 (ASIC 28nm) | 200 | 500 | 800 | MHz |
| CPI (理想) | - | 1.0 | - | cycles |
| CPI (实际) | 1.1 | 1.18 | 1.4 | cycles |
| Load-Use停顿 | - | 1 | - | cycle |
| JAL惩罚 | 1 | 1 | 1 | cycle |
| JALR惩罚（无数据冒险） | 1 | 1 | 1 | cycle |
| JALR惩罚（rs1数据冒险） | 2 | 3 | 4 | cycles |
| 条件分支惩罚 (跳转) | 2 | 2 | 2 | cycles |
| 条件分支惩罚 (不跳转) | 0 | 0 | 0 | cycles |

#### 3.1.2 使用分支预测（BTB + 2-bit 饱和计数器）

| 参数 | 最小值 | 典型值 | 最大值 | 单位 |
|-----|-------|-------|-------|------|
| 工作频率 (FPGA) | 50 | 100 | 150 | MHz |
| CPI (理想) | - | 1.0 | - | cycles |
| CPI (实际) | 1.05 | 1.11 | 1.25 | cycles |
| 条件分支惩罚 (预测正确) | 0 | 0 | 0 | cycles |
| 条件分支惩罚 (预测错误) | 1 | 1 | 1 | cycle |
| BTB 预测准确率 | 80% | 88% | 95% | % |

### 3.2 吞吐量

```
无分支预测:
  IPC ≈ 0.85，MIPS ≈ 85 @ 100 MHz

使用分支预测:
  IPC ≈ 0.90，MIPS ≈ 90 @ 100 MHz
  提升：约 6%

对循环密集程序额外提升：
  无预测：IPC ≈ 0.30-0.34
  有预测：IPC ≈ 0.35-0.55（相对提升 15-30%）
```

---

## 4. 物理规格

### 4.1 FPGA实现

#### 4.1.1 Xilinx 7系列

| 配置 | LUT | FF | BRAM | DSP | 器件 |
|-----|-----|----|----|-----|------|
| 标准（实测） | ~1.8K | - | 0 | 0 | XC7A35T |

#### 4.1.2 Intel Cyclone V

| 配置 | ALM | Register | M10K |
|-----|-----|----------|------|
| 标准 | - | - | 0 |

### 4.2 ASIC实现

#### 4.2.1 28nm工艺

| 参数 | 值 |
|-----|---|
| 核心面积 | < 0.05 mm² |
| 门数 | ~30K gates |
| 动态功耗 @ 100MHz | 8-12 mW |
| 静态功耗 | 1-2 mW |
| 工作电压 | 1.0V (典型) |

---

## 5. 接口规格

### 5.1 时钟和复位

```verilog
input clk;        // 主时钟
input rst_n;      // 异步复位，低电平有效
```

**时序要求**:
- 复位脉宽: ≥ 2个时钟周期
- 复位释放: 同步到时钟上升沿

### 5.2 指令AXI4-Lite接口

#### 5.2.1 读地址通道 (AR)

```verilog
output [31:0] i_axi_araddr;    // 读地址
output [2:0]  i_axi_arprot;    // 保护类型 = 3'b101
output        i_axi_arvalid;   // 地址有效
input         i_axi_arready;   // 地址就绪
```

#### 5.2.2 读数据通道 (R)

```verilog
input  [31:0] i_axi_rdata;     // 读数据
input  [1:0]  i_axi_rresp;     // 响应 (00=OKAY, 10=SLVERR)
input         i_axi_rvalid;    // 数据有效
output        i_axi_rready;    // 读取就绪（由Skid Buffer控制，非固定1）
```

**说明**: 指令 AXI 接口采用全流水线模式，支持多个请求同时在途（深度4 FIFO）。`i_axi_rready` 在 IF/ID 停顿且 Skid Buffer 满时可能为0，其余时刻为1。

### 5.3 数据AXI4-Lite接口

**说明**: 数据接口外部（CPU侧）为 32-bit 数据宽度，但内部 DCache 与主存交互时采用 64-bit AXI4-Lite（效率优化）。CPU 侧接口的 32-bit 读写会被自动扩展/缩减到 64-bit AXI 事务。

#### 5.3.1 读地址通道 (AR)

```verilog
output [31:0] d_axi_araddr;    // 读地址
output [2:0]  d_axi_arprot;    // 保护类型 = 3'b100
output        d_axi_arvalid;   // 地址有效
input         d_axi_arready;   // 地址就绪
```

#### 5.3.2 读数据通道 (R)

```verilog
input  [31:0] d_axi_rdata;     // 读数据
input  [1:0]  d_axi_rresp;     // 响应
input         d_axi_rvalid;    // 数据有效
output        d_axi_rready;    // 读取就绪 = 1'b1
```

#### 5.3.3 写地址通道 (AW)

```verilog
output [31:0] d_axi_awaddr;    // 写地址
output [2:0]  d_axi_awprot;    // 保护类型 = 3'b100
output        d_axi_awvalid;   // 地址有效
input         d_axi_awready;   // 地址就绪
```

#### 5.3.4 写数据通道 (W)

```verilog
output [31:0] d_axi_wdata;     // 写数据
output [3:0]  d_axi_wstrb;     // 字节选通
output        d_axi_wvalid;    // 数据有效
input         d_axi_wready;    // 写入就绪
```

#### 5.3.5 写响应通道 (B)

```verilog
input  [1:0]  d_axi_bresp;     // 写响应
input         d_axi_bvalid;    // 响应有效
output        d_axi_bready;    // 响应就绪 = 1'b1
```

### 5.4 异常信号接口

```verilog
output inst_addr_misaligned;   // 指令地址未对齐
output illegal_inst;           // 非法指令
output load_addr_misaligned;   // Load地址未对齐
output store_addr_misaligned;  // Store地址未对齐
output ecall_exception;        // ECALL异常
output ebreak_exception;       // EBREAK异常
```

**特性**:
- 所有异常信号为脉冲，持续1个时钟周期
- 高电平有效
- 可同时输出多个异常信号

### 5.5 调试接口 (可选)

```verilog
output [31:0] debug_pc;        // 当前PC
output [31:0] debug_inst;      // 当前指令
```

---

## 6. 参数配置

### 6.1 核心参数

```verilog
parameter XLEN = 32;                      // 数据宽度(固定)
parameter ILEN = 32;                      // 指令宽度(固定)
parameter ADDR_WIDTH = 32;                // 地址宽度
parameter REG_NUM = 32;                   // 寄存器数量(固定)
```

### 6.2 总线参数

```verilog
parameter AXI_ADDR_WIDTH = 32;            // AXI地址宽度
parameter AXI_DATA_WIDTH = 32;            // AXI数据宽度(固定)
parameter AXI_PROT_WIDTH = 3;             // AXI保护信号宽度
parameter AXI_STRB_WIDTH = 4;             // AXI字节选通宽度
```

### 6.3 优化参数

```verilog
parameter ENABLE_FORWARDING = 1;          // 数据前递使能
                                          // 0: 禁用(需更多stall), 1: 使能(推荐)

parameter ENABLE_MISALIGN_TRAP = 1;       // 未对齐异常使能
                                          // 0: 无对齐检查, 1: 检测并输出异常信号

parameter RESET_VECTOR = 32'h0000_0000;   // 复位向量地址
```

### 6.4 配置示例

#### 6.4.1 最小面积配置

```verilog
parameter ENABLE_FORWARDING = 0;
parameter ENABLE_MISALIGN_TRAP = 0;

// 预期: LUT < 1.8K, CPI ~1.5（更多数据冒险stall）
```

#### 6.4.2 标准配置（推荐）

```verilog
parameter ENABLE_FORWARDING = 1;
parameter ENABLE_MISALIGN_TRAP = 1;

// 实测（Xilinx 7系列）: ~1.8K LUT, CPI ~1.18
```

---

## 7. 操作模式

### 7.1 复位行为

**复位时**:
1. PC设置为RESET_VECTOR
2. 所有流水线寄存器清零
3. 通用寄存器清零(除x0外)
4. 所有控制信号无效

**复位后**:
1. 从RESET_VECTOR地址开始取指
2. 正常流水线执行

### 7.2 正常执行模式

1. **IF**: 从i_axi接口取指令
2. **ID**: 译码并读寄存器
3. **EX**: 执行ALU运算
4. **MEM**: 通过d_axi接口访存
5. **WB**: 写回寄存器

### 7.3 停顿模式

**触发条件**:
- Load-Use 数据冒险（Load 后紧接使用结果的指令）
- JALR rs1 数据冒险（rs1 正在被 EX 或 MEM 阶段更新）
- AXI 总线未就绪（数据访存）

**行为**:
- 保持 IF/ID 流水线寄存器内容不变
- 向 EX 阶段插入气泡（Load-Use 时）

### 7.4 冲刷模式

**触发条件**:
- JAL/JALR 指令（ID 阶段早期跳转）→ 冲刷 IF
- 条件分支跳转（EX 阶段判断）→ 冲刷 IF + ID
- EX 阶段无条件跳转 → 冲刷 IF + ID

**行为**:
- 清除错误取出的指令（插入 NOP 气泡）
- 从目标地址重新取指
- 通过 `pending_discard` 丢弃 AXI 在途的过期响应

---

## 8. 时序要求

### 8.1 建立时间和保持时间

| 信号 | 建立时间 | 保持时间 |
|-----|---------|---------|
| rst_n | 5ns | 0ns |
| AXI输入信号 | 2ns | 1ns |

### 8.2 输出延迟

| 信号 | 最大延迟 |
|-----|---------|
| AXI输出信号 | 8ns (from clk) |
| 异常信号 | 10ns (from clk) |

### 8.3 时钟约束

```tcl
# Xilinx XDC
create_clock -period 10.0 [get_ports clk]
set_input_delay -clock clk 2.0 [all_inputs]
set_output_delay -clock clk 2.0 [all_outputs]
```

---

## 9. 电气特性

### 9.1 FPGA (Xilinx 7系列)

| 参数 | 条件 | 最小值 | 典型值 | 最大值 | 单位 |
|-----|------|-------|-------|-------|------|
| 工作电压 | VCCO | 1.14 | 1.20 | 1.26 | V |
| 输入高电平 | VIH | 0.65×VCCO | - | VCCO | V |
| 输入低电平 | VIL | 0 | - | 0.35×VCCO | V |
| 输出高电平 | VOH | 0.8×VCCO | - | VCCO | V |
| 输出低电平 | VOL | 0 | - | 0.2×VCCO | V |

### 9.2 ASIC (28nm)

| 参数 | 条件 | 最小值 | 典型值 | 最大值 | 单位 |
|-----|------|-------|-------|-------|------|
| 核心电压 | VDD | 0.95 | 1.00 | 1.05 | V |
| I/O电压 | VDDIO | 1.71 | 1.80 | 1.89 | V |
| 工作温度 | - | -40 | 25 | 125 | °C |

---

## 10. 环境规格

### 10.1 工作条件

| 参数 | 最小值 | 最大值 | 单位 |
|-----|-------|-------|------|
| 环境温度 | -40 | 85 | °C |
| 相对湿度 | 10 | 90 | % |

### 10.2 存储条件

| 参数 | 最小值 | 最大值 | 单位 |
|-----|-------|-------|------|
| 环境温度 | -55 | 125 | °C |
| 相对湿度 | 5 | 95 | % |

---

## 11. 质量和可靠性

### 11.1 验证覆盖率

| 项目 | 目标 |
|-----|------|
| 指令覆盖率 | 100% |
| 代码覆盖率 | > 95% |
| 分支覆盖率 | > 90% |
| FSM覆盖率 | 100% |

### 11.2 测试要求

- 通过RISC-V官方测试集 (riscv-tests)
- 通过所有功能验证用例
- 通过AXI4-Lite协议检查
- 时序分析无违例

---

## 12. 合规性

### 12.1 符合标准

- ✓ RISC-V RV32I Base Integer Instruction Set
- ✓ ARM AMBA AXI4-Lite Protocol
- ✓ IEEE 1364-2005 (Verilog HDL)

### 12.2 不符合项

- ✗ RISC-V Privileged Architecture (不实现完整M-Mode)
- ✗ RISC-V Debug Specification (不实现调试模块)

---

## 13. 修订历史

| 版本 | 日期 | 修订内容 | 作者 |
|-----|------|---------|------|
| v1.0 | 2026-02-15 | 初始版本 | - |
| v1.1 | 2026-02-17 | 更新以反映实现架构：新增ID早期跳转、寄存器堆多级内部前递、全流水线AXI接口描述；删除ENABLE_PIPELINE_REGS/ENABLE_CLOCK_GATING等未实现参数；修正CPI和分支惩罚性能数据 | - |
| v1.2 | 2026-02-17 | 更新FPGA资源数据：Xilinx 7系列实测约1.8K LUT | - |
| v1.3 | 2026-02-19 | 新增缓存子系统规格（2.4）：ICache、DCache Write-Back + Write-Allocate + Write Buffer；修正AXI接口说明；补充主要特性列表 | - |

---

## 14. 附录

### 14.1 术语表

| 术语 | 定义 |
|-----|------|
| CPI | Cycles Per Instruction, 每指令周期数 |
| IPC | Instructions Per Cycle, 每周期指令数 |
| MIPS | Million Instructions Per Second, 百万指令每秒 |
| DMIPS | Dhrystone MIPS |
| RAW | Read After Write, 写后读数据冒险 |
| NOP | No Operation, 空操作 |

### 14.2 参考文档

1. RISC-V Instruction Set Manual, Volume I (版本 20191213)
2. ARM AMBA AXI4-Lite Protocol Specification (版本 2.0)
3. 架构设计文档 (docs/architecture.md)
4. 用户手册 (待编写)

---

**文档结束**
