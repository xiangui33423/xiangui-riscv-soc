# 第7章 异常处理

## 7.1 异常概述

本设计实现基础的异常检测功能，但**不包含完整的异常处理器**。检测到的异常通过信号输出到CPU外部，由外部系统（操作系统、调试器等）处理。

### 7.1.1 支持的异常

| 异常类型 | 检测阶段 | 信号名 |
|---------|---------|--------|
| 指令地址未对齐 | IF | inst_addr_misaligned |
| 非法指令 | ID | illegal_inst |
| Load地址未对齐 | MEM | load_addr_misaligned |
| Store地址未对齐 | MEM | store_addr_misaligned |
| ECALL | EX | ecall_exception |
| EBREAK | EX | ebreak_exception |

---

## 7.2 指令地址未对齐

### 7.2.1 检测条件

RISC-V指令必须4字节对齐，PC的低2位必须为0。

### 7.2.2 实现

```verilog
// IF阶段
wire inst_addr_misaligned = (pc[1:0] != 2'b00);

// 输出异常信号
assign inst_addr_misaligned_o = inst_addr_misaligned && if_valid;
```

---

## 7.3 非法指令

### 7.3.1 检测条件

指令的opcode、funct3、funct7组合非法。

### 7.3.2 实现

```verilog
// ID阶段
wire [6:0] opcode = inst[6:0];
wire [2:0] funct3 = inst[14:12];
wire [6:0] funct7 = inst[31:25];

// 检查opcode是否合法
wire valid_opcode = (opcode == 7'b0110111) ||  // LUI
                    (opcode == 7'b0010111) ||  // AUIPC
                    (opcode == 7'b1101111) ||  // JAL
                    (opcode == 7'b1100111) ||  // JALR
                    (opcode == 7'b1100011) ||  // BRANCH
                    (opcode == 7'b0000011) ||  // LOAD
                    (opcode == 7'b0100011) ||  // STORE
                    (opcode == 7'b0010011) ||  // OP-IMM
                    (opcode == 7'b0110011) ||  // OP
                    (opcode == 7'b0001111) ||  // FENCE
                    (opcode == 7'b1110011);    // SYSTEM

// 检查funct7（仅R-type需要）
wire is_r_type = (opcode == 7'b0110011);
wire valid_funct7 = !is_r_type ||
                    (funct7 == 7'b0000000) ||
                    (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101));

// 非法指令
wire illegal_inst = !valid_opcode || !valid_funct7;

assign illegal_inst_o = illegal_inst && id_valid;
```

---

## 7.4 访存地址未对齐

### 7.4.1 对齐要求

| 访存类型 | 对齐要求 | 检查条件 |
|---------|---------|---------|
| Byte (LB/LBU/SB) | 无 | - |
| Half-word (LH/LHU/SH) | 2字节对齐 | addr[0] == 0 |
| Word (LW/SW) | 4字节对齐 | addr[1:0] == 00 |

### 7.4.2 实现

```verilog
// MEM阶段
wire [1:0] addr_low = mem_addr[1:0];

// Load地址对齐检查
wire load_misalign = mem_read && (
  (mem_size == 3'b001 && addr_low[0] != 1'b0) ||  // Half-word
  (mem_size == 3'b010 && addr_low != 2'b00)       // Word
);

// Store地址对齐检查
wire store_misalign = mem_write && (
  (mem_size == 3'b001 && addr_low[0] != 1'b0) ||  // Half-word
  (mem_size == 3'b010 && addr_low != 2'b00)       // Word
);

assign load_addr_misaligned_o = load_misalign && mem_valid;
assign store_addr_misaligned_o = store_misalign && mem_valid;
```

**配置选项**:

```verilog
parameter ENABLE_MISALIGN_TRAP = 1;

// 如果禁用对齐检查，硬件自动处理未对齐访问
// 如果使能，则输出异常信号
```

---

## 7.5 ECALL指令

### 7.5.1 指令编码

```
指令: ecall
编码: 0x00000073
opcode = 1110011 (SYSTEM)
funct3 = 000
imm[11:0] = 0x000
```

### 7.5.2 检测与输出

```verilog
// ID阶段识别
wire is_ecall = (opcode == 7'b1110011) &&
                (funct3 == 3'b000) &&
                (inst[31:20] == 12'h000);

// EX阶段输出异常信号
assign ecall_exception = id_ex_ecall && id_ex_valid;
```

### 7.5.3 用途

- **系统调用**: 用户程序请求操作系统服务
- **模拟器接口**: 测试程序与模拟器交互

**示例**:

```assembly
# 退出程序 (模拟器)
li a7, 93         # syscall number: exit
li a0, 0          # exit code
ecall

# 打印字符串
li a7, 64         # syscall number: write
li a0, 1          # fd = stdout
la a1, msg        # buffer
li a2, 13         # length
ecall
```

---

## 7.6 EBREAK指令

### 7.6.1 指令编码

```
指令: ebreak
编码: 0x00100073
opcode = 1110011 (SYSTEM)
funct3 = 000
imm[11:0] = 0x001
```

### 7.6.2 检测与输出

```verilog
// ID阶段识别
wire is_ebreak = (opcode == 7'b1110011) &&
                 (funct3 == 3'b000) &&
                 (inst[31:20] == 12'h001);

// EX阶段输出异常信号
assign ebreak_exception = id_ex_ebreak && id_ex_valid;
```

### 7.6.3 用途

- **调试断点**: GDB等调试器设置断点
- **程序暂停**: 手动插入停止点

**示例**:

```assembly
    addi x1, x1, 1
    ebreak           # 断点，调试器会在此停止
    addi x2, x2, 1
```

---

## 7.7 异常处理流程

### 7.7.1 异常检测

```
IF阶段: 指令地址未对齐
  ↓
ID阶段: 非法指令
  ↓
EX阶段: ECALL/EBREAK
  ↓
MEM阶段: Load/Store地址未对齐
```

### 7.7.2 异常信号输出

所有异常信号输出到CPU顶层端口:

```verilog
module riscv32i_cpu (
  // ... 其他信号

  // 异常输出
  output inst_addr_misaligned,
  output illegal_inst,
  output load_addr_misaligned,
  output store_addr_misaligned,
  output ecall_exception,
  output ebreak_exception
);
```

### 7.7.3 外部处理

外部系统可以:
1. **监测异常信号**: 轮询或中断方式
2. **暂停CPU**: 通过复位或时钟门控
3. **读取状态**: 获取PC、寄存器等信息
4. **处理异常**:
   - ECALL: 执行系统调用
   - EBREAK: 进入调试器
   - 其他: 终止程序或记录错误

---

## 7.8 异常优先级

当多个异常同时发生时，按流水线阶段顺序处理:

1. **IF阶段**: 指令地址未对齐（最高优先级）
2. **ID阶段**: 非法指令
3. **EX阶段**: ECALL/EBREAK
4. **MEM阶段**: Load/Store地址未对齐（最低优先级）

**实现**:

```verilog
// 只输出最早阶段的异常
wire any_exception = inst_addr_misaligned ||
                     illegal_inst ||
                     ecall_exception ||
                     ebreak_exception ||
                     load_addr_misaligned ||
                     store_addr_misaligned;

// 发生异常时冲刷后续指令
assign flush_on_exception = any_exception;
```

---

## 7.9 异常检测模块

```verilog
module exception_detector (
  // IF阶段
  input  [31:0] pc,
  input         if_valid,

  // ID阶段
  input  [31:0] inst,
  input         id_valid,

  // EX阶段
  input         ecall,
  input         ebreak,
  input         ex_valid,

  // MEM阶段
  input  [31:0] mem_addr,
  input         mem_read,
  input         mem_write,
  input  [2:0]  mem_size,
  input         mem_valid,

  // 异常输出
  output        inst_addr_misaligned,
  output        illegal_inst,
  output        ecall_exception,
  output        ebreak_exception,
  output        load_addr_misaligned,
  output        store_addr_misaligned
);

  // IF: 指令地址未对齐
  assign inst_addr_misaligned = (pc[1:0] != 2'b00) && if_valid;

  // ID: 非法指令
  wire [6:0] opcode = inst[6:0];
  wire [2:0] funct3 = inst[14:12];
  wire [6:0] funct7 = inst[31:25];

  wire valid_opcode = (opcode == 7'b0110111) || (opcode == 7'b0010111) ||
                      (opcode == 7'b1101111) || (opcode == 7'b1100111) ||
                      (opcode == 7'b1100011) || (opcode == 7'b0000011) ||
                      (opcode == 7'b0100011) || (opcode == 7'b0010011) ||
                      (opcode == 7'b0110011) || (opcode == 7'b0001111) ||
                      (opcode == 7'b1110011);

  wire is_r_type = (opcode == 7'b0110011);
  wire valid_funct7 = !is_r_type ||
                      (funct7 == 7'b0000000) ||
                      (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101));

  assign illegal_inst = (!valid_opcode || !valid_funct7) && id_valid;

  // EX: ECALL/EBREAK
  assign ecall_exception = ecall && ex_valid;
  assign ebreak_exception = ebreak && ex_valid;

  // MEM: 访存地址未对齐
  wire [1:0] addr_low = mem_addr[1:0];

  assign load_addr_misaligned = mem_read && mem_valid && (
    (mem_size == 3'b001 && addr_low[0] != 1'b0) ||
    (mem_size == 3'b010 && addr_low != 2'b00)
  );

  assign store_addr_misaligned = mem_write && mem_valid && (
    (mem_size == 3'b001 && addr_low[0] != 1'b0) ||
    (mem_size == 3'b010 && addr_low != 2'b00)
  );

endmodule
```

---

## 7.10 测试用例

### 7.10.1 ECALL测试

```assembly
.section .text
.globl _start

_start:
    li a7, 93         # exit syscall
    li a0, 0          # exit code
    ecall             # 触发ecall_exception
    # 不应该执行到这里
```

### 7.10.2 EBREAK测试

```assembly
    addi x1, x0, 1
    ebreak            # 触发ebreak_exception
    addi x2, x0, 2    # 调试器会在ebreak处停止
```

### 7.10.3 非法指令测试

```assembly
    .word 0xFFFFFFFF  # 非法指令
    # 触发illegal_inst
```

### 7.10.4 地址未对齐测试

```assembly
    lui  x1, 0x10000
    lw   x2, 1(x1)    # 地址未4字节对齐
    # 触发load_addr_misaligned
```

---

## 7.11 与外部系统集成

### 7.11.1 简单监控系统

```verilog
module simple_monitor (
  input         clk,
  input         rst_n,

  // CPU异常信号
  input         ecall_exception,
  input         ebreak_exception,
  input         illegal_inst,
  input         inst_addr_misaligned,
  input         load_addr_misaligned,
  input         store_addr_misaligned,

  // CPU控制
  output reg    cpu_halt,
  output reg [2:0] exception_code
);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cpu_halt <= 1'b0;
      exception_code <= 3'b0;
    end else begin
      if (ecall_exception) begin
        exception_code <= 3'b001;
        // 处理系统调用，不暂停
      end else if (ebreak_exception) begin
        cpu_halt <= 1'b1;
        exception_code <= 3'b010;
      end else if (illegal_inst) begin
        cpu_halt <= 1'b1;
        exception_code <= 3'b011;
      end else if (inst_addr_misaligned ||
                   load_addr_misaligned ||
                   store_addr_misaligned) begin
        cpu_halt <= 1'b1;
        exception_code <= 3'b100;
      end
    end
  end

endmodule
```

### 7.11.2 系统调用接口

```verilog
module syscall_handler (
  input         clk,
  input         ecall_exception,
  input  [31:0] a7,  // syscall number
  input  [31:0] a0,  // arg0
  input  [31:0] a1,  // arg1
  output reg [31:0] result
);

  always @(posedge clk) begin
    if (ecall_exception) begin
      case (a7)
        32'd93: begin  // exit
          $display("Program exit with code %d", a0);
          $finish;
        end
        32'd64: begin  // write
          // 实现写操作
        end
        default: begin
          $display("Unknown syscall: %d", a7);
        end
      endcase
    end
  end

endmodule
```

---

## 7.12 总结

### 7.12.1 实现特点

- **轻量级**: 仅检测异常，不包含完整处理器
- **信号输出**: 所有异常通过端口输出
- **外部处理**: 由外部系统决定如何处理
- **灵活性**: 可配置是否检测地址对齐

### 7.12.2 支持的异常

| 异常 | 检测 | 处理 |
|-----|------|------|
| 指令地址未对齐 | ✓ | 外部 |
| 非法指令 | ✓ | 外部 |
| ECALL | ✓ | 外部 |
| EBREAK | ✓ | 外部 |
| Load地址未对齐 | ✓ | 外部 |
| Store地址未对齐 | ✓ | 外部 |

### 7.12.3 不支持的功能

- ❌ 异常向量表
- ❌ 异常PC保存
- ❌ 中断处理
- ❌ CSR寄存器
- ❌ MRET指令

---

[← 上一章: 流水线冒险处理](./06_hazard_handling.md)
