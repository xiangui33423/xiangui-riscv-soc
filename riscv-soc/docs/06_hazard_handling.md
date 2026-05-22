# 第6章 流水线冒险处理

## 6.1 冒险概述

流水线冒险(Hazard)是指指令无法在预定时钟周期执行的情况。本设计需要处理三类冒险：

1. **结构冒险**: 硬件资源冲突
2. **数据冒险**: 数据依赖
3. **控制冒险**: 分支和跳转

---

## 6.2 结构冒险

### 6.2.1 寄存器堆冲突

**问题**: ID阶段读，WB阶段写

**解决方案**: 寄存器堆内部多级前递

寄存器堆的读端口包含三级前递逻辑，优先级从高到低：

```verilog
// 优先级: ID/EX(EX执行结果) > WB写入 > EX/MEM阶段 > 寄存器数组
assign rs1_data = (rs1_addr == 5'h0) ? 32'h0 :
    (id_ex_reg_write  && rs1_addr == id_ex_rd_addr)  ? id_ex_rd_data  :  // 最新EX结果
    (reg_write        && rs1_addr == rd_addr)         ? rd_data        :  // WB当周写入
    (ex_mem_reg_write && rs1_addr == ex_mem_rd_addr)  ? ex_mem_rd_data :  // MEM阶段
    regs[rs1_addr];
```

注意：Load 指令的结果在 MEM 阶段完成后才可用，ID/EX 和 EX/MEM 前递仅适用于非 Load 指令（`!id_ex_mem_read` / `!ex_mem_mem_read`）。

### 6.2.2 存储器冲突

**问题**: IF取指令，MEM访问数据

**解决方案**: 哈佛架构 - 分离指令和数据AXI接口

**结论**: 本设计无结构冒险

---

## 6.3 数据冒险

### 6.3.1 RAW冒险

后续指令需要前面指令未写回的结果。

```assembly
add x1, x2, x3    # 写x1
sub x4, x1, x5    # 读x1 - RAW冒险
```

### 6.3.2 数据前递

**前递单元**:

```verilog
module forwarding_unit (
  input [4:0] id_ex_rs1_addr,
  input [4:0] id_ex_rs2_addr,
  input [4:0] ex_mem_rd_addr,
  input       ex_mem_reg_write,
  input [4:0] mem_wb_rd_addr,
  input       mem_wb_reg_write,
  output reg [1:0] forward_a,
  output reg [1:0] forward_b
);

  // rs1前递
  always @(*) begin
    if (ex_mem_reg_write && ex_mem_rd_addr != 0 &&
        ex_mem_rd_addr == id_ex_rs1_addr)
      forward_a = 2'b10;  // 从EX/MEM前递
    else if (mem_wb_reg_write && mem_wb_rd_addr != 0 &&
             mem_wb_rd_addr == id_ex_rs1_addr)
      forward_a = 2'b01;  // 从MEM/WB前递
    else
      forward_a = 2'b00;  // 不前递
  end

  // rs2前递(同理)
  // ...
endmodule
```

**前递选择**:

```verilog
// EX阶段
case (forward_a)
  2'b00: alu_in1 = id_ex_rs1_data;
  2'b01: alu_in1 = mem_wb_write_data;
  2'b10: alu_in1 = ex_mem_alu_result;
endcase
```

### 6.3.3 Load-Use冒险

**问题**: Load数据在MEM阶段才可用，下条指令在EX阶段就需要

```assembly
lw  x1, 0(x2)     # MEM阶段数据可用
add x3, x1, x4    # EX阶段需要x1
```

**解决**: 停顿1周期

```verilog
wire load_use_hazard = id_ex_mem_read &&
                       ((id_ex_rd_addr == id_rs1_addr) ||
                        (id_ex_rd_addr == id_rs2_addr)) &&
                       (id_ex_rd_addr != 5'b0);

if (load_use_hazard) begin
  stall_if = 1'b1;
  stall_id = 1'b1;
  flush_ex = 1'b1;  // 插入气泡
end
```

---

## 6.4 控制冒险

### 6.4.1 分支/跳转惩罚

| 指令类型 | 判断/处理阶段 | 惩罚周期 | 说明 |
|---------|------------|---------|------|
| JAL | ID（早期跳转） | 1周期 | ID阶段直接计算目标并更新PC |
| JALR | ID（早期跳转） | 1周期 | ID阶段用rs1计算目标；若rs1有数据冒险则额外stall |
| 条件分支(跳转) | EX | 2周期 | 需要ALU比较结果 |
| 条件分支(不跳转) | EX | 0周期 | 不需要flush |

### 6.4.2 流水线冲刷

控制冒险处理分为 ID 阶段早期跳转（JAL/JALR）和 EX 阶段分支两种情况：

```verilog
// EX阶段控制冒险：branch或EX-jump，冲刷IF和ID
if (branch_taken || jump_ex) begin
    flush_if = 1'b1;
    flush_id = 1'b1;
end

// ID阶段控制冒险（早期跳转）：只冲刷IF
// （ID中的跳转指令本身需要保留，不能冲刷ID）
if (jump_id && !branch_taken && !jump_ex) begin
    flush_if = 1'b1;
end
```

**优先级**: 当 ID 和 EX 同时有控制冒险时，忽略 EX 的冒险（因为 ID 的早期跳转已经处理了控制流，EX 的跳转是旧指令残留信号）。

### 6.4.3 分支预测与目标缓冲 (Branch Target Buffer, BTB)

#### 问题

当前设计中，条件分支（taken）的惩罚为 **2 周期**，对循环密集程序影响很大。

#### 解决方案：2-bit 饱和计数器 + BTB

**BTB 存储结构**：
- **16 个条目**（可配置）
- **每个条目**：tag（28位）+ target（32位）+ pred（2位）+ valid（1位）

**预测状态**：
```
2'b11: Strongly Taken    (强预测为跳转)
2'b10: Weakly Taken      (弱预测为跳转)
2'b01: Weakly Not Taken  (弱预测为不跳转)
2'b00: Strongly Not Taken(强预测为不跳转)
```

#### IF 阶段（预测）

```verilog
// 用 PC[3:0] 索引 BTB，检查 tag 和 valid
if (btb_hit && btb_pred[1] == 1'b1) begin
    // 预测跳转
    pc_next = btb_target;
    pred_taken_if = 1'b1;
end else begin
    // 预测顺序执行
    pc_next = pc + 4;
    pred_taken_if = 1'b0;
end
```

#### EX 阶段（验证与更新）

```verilog
if (is_branch && ex_valid) begin
    // 计算实际结果
    actual_taken = branch_cond;
    actual_target = ex_pc + imm;

    // 预测失败
    if (actual_taken != if_id_pred_taken) begin
        flush_if = 1'b1;
        flush_id = 1'b1;
    end

    // 更新 BTB（2-bit 饱和计数器）
    case (btb_pred)
        2'b11: if (!actual_taken) btb_pred <= 2'b10;
        2'b10: if (!actual_taken) btb_pred <= 2'b01;
        2'b01: if (actual_taken)  btb_pred <= 2'b10;
        2'b00: if (actual_taken)  btb_pred <= 2'b01;
    endcase

    if (actual_taken)
        btb_target <= actual_target;
end
```

#### 性能改进

| 场景 | 原惩罚 | 新惩罚 | 改进 |
|------|-------|---------|------|
| 分支 taken (预测正确) | 2 cycles | 0 cycles | 节省 2 cycles |
| 分支 taken (预测错误) | 2 cycles | 1 cycle | 节省 1 cycle |
| 分支 not taken | 0 cycles | 0 cycles | 无变化 |

**预期效果**：
- 总体预测准确率 ~85-90%
- IPC 提升 7-8%（一般程序）
- IPC 提升 15-30%（循环密集程序）
- CPI 从 1.18 降至 1.10

---

## 6.5 冒险检测单元

```verilog
module hazard_detection_unit (
  // ID阶段
  input [4:0]  id_rs1_addr,
  input [4:0]  id_rs2_addr,
  input        jump_id,          // ID阶段早期跳转
  input        jalr_id,          // JALR指令标志
  input [31:0] jump_target_id,   // ID跳转目标
  input [31:0] if_id_pc,         // IF/ID寄存器中的PC

  // ID/EX阶段
  input [4:0]  id_ex_rd_addr,
  input        id_ex_mem_read,
  input        id_ex_reg_write,

  // EX/MEM阶段
  input [4:0]  ex_mem_rd_addr,
  input        ex_mem_mem_read,
  input        ex_mem_reg_write,

  // EX阶段
  input        branch_taken,
  input        jump,

  // 控制信号
  output reg   stall_if,
  output reg   stall_id,
  output reg   flush_if,
  output reg   flush_id,
  output reg   flush_ex
);
```

### 6.5.1 Load-Use 冒险

```verilog
wire load_use_hazard = id_ex_mem_read && (id_ex_rd_addr != 5'h0) &&
                       ((id_ex_rd_addr == id_rs1_addr) ||
                        (id_ex_rd_addr == id_rs2_addr));

if (load_use_hazard) begin
    stall_if = 1'b1;
    stall_id = 1'b1;
    flush_ex = 1'b1;  // 插入气泡
end
```

### 6.5.2 JALR 数据冒险

JALR 在 ID 阶段需要 rs1 的最新值。若 rs1 正在被 EX 或 MEM 阶段的写操作更新，则必须 stall 等待：

```verilog
wire jalr_data_hazard =
    jalr_id && (
        // rs1 被EX阶段Load写（保守）
        (id_ex_mem_read  && id_ex_rd_addr  != 0 && id_ex_rd_addr  == id_rs1_addr) ||
        // rs1 被MEM阶段Load写
        (ex_mem_mem_read && ex_mem_rd_addr != 0 && ex_mem_rd_addr == id_rs1_addr) ||
        // rs1 被EX阶段任意写指令（保守）
        (id_ex_reg_write  && id_ex_rd_addr  != 0 && id_ex_rd_addr  == id_rs1_addr) ||
        // rs1 被MEM阶段任意写指令
        (ex_mem_reg_write && ex_mem_rd_addr != 0 && ex_mem_rd_addr == id_rs1_addr)
    );

if (jalr_data_hazard) begin
    stall_if = 1'b1;
    stall_id = 1'b1;
    // 不 flush_ex：EX中的指令需要正常执行完成
end
```

---

## 6.6 性能影响

### 6.6.1 无分支预测

```
CPI = 1.0 + Load-Use停顿 + 控制冒险惩罚

估算:
  Load-Use:   +0.03  (每次 1 周期 stall)
  JAL:        1 周期惩罚（ID早期跳转）
  JALR:       1 周期基础惩罚（ID早期跳转）
              若rs1有数据冒险则额外stall 1-2周期
  条件分支:   2 周期惩罚（taken时），0周期（not taken时）
              平均惩罚 ≈ 2 × P(taken) ≈ 0.2-0.3 cycles
  总控制冒险: +0.15
  总CPI ≈ 1.18
```

### 6.6.2 使用分支预测（推荐）

```
CPI = 1.0 + Load-Use停顿 + 优化后控制冒险惩罚

估算:
  Load-Use:        +0.03
  JAL:             1 周期（无变化）
  JALR:            1 周期（无变化）
  条件分支 w/ BTB:
    - 预测正确(~88%): 0 cycles
    - 预测错误(~12%): 1 cycle
    - 平均惩罚 ≈ 0.12 cycles
  总控制冒险:      +0.08 (相比原来的 +0.15 减少 47%)
  总CPI ≈ 1.11      (相比原来的 1.18 改进 6%)
```

**循环密集型程序（如 qsort, queen, dinic）的额外收益**：
- 循环末尾分支被强预测为 taken
- 首次执行预测错误（冷启动），之后持续正确
- IPC 提升：相对改进 15-30%
  - 无预测：IPC ≈ 0.30-0.34
  - 有预测：IPC ≈ 0.35-0.55

---

[← 上一章: 指令集支持](./05_instruction_set.md) | [下一章: 异常处理 →](./07_exception_handling.md)
