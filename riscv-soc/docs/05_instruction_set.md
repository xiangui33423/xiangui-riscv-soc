# 第5章 指令集支持

## 5.1 RV32I基础指令集概述

本处理器完整实现了RV32I基础整数指令集，共40条指令。RV32I是RISC-V架构的基础，提供了通用计算所需的最小指令集。

### 5.1.1 指令分类

| 类别 | 数量 | 说明 |
|-----|------|------|
| 算术逻辑运算 | 10 | ADD, SUB, AND, OR, XOR, SLL, SRL, SRA, SLT, SLTU |
| 立即数运算 | 9 | ADDI, ANDI, ORI, XORI, SLTI, SLTIU, SLLI, SRLI, SRAI |
| 访存指令 | 8 | LB, LH, LW, LBU, LHU, SB, SH, SW |
| 分支指令 | 6 | BEQ, BNE, BLT, BGE, BLTU, BGEU |
| 跳转指令 | 2 | JAL, JALR |
| 上位立即数 | 2 | LUI, AUIPC |
| 系统指令 | 2 | ECALL, EBREAK |
| 其他 | 1 | FENCE |
| **总计** | **40** | |

### 5.1.2 指令格式

RV32I使用6种基本指令格式：

```
R-type: [funct7|  rs2 |  rs1 |funct3|  rd  |opcode]
        31    25 24  20 19  15 14  12 11   7 6    0

I-type: [     imm[11:0]     |  rs1 |funct3|  rd  |opcode]
        31              20 19  15 14  12 11   7 6    0

S-type: [imm[11:5]|  rs2 |  rs1 |funct3|imm[4:0]|opcode]
        31      25 24  20 19  15 14  12 11     7 6    0

B-type: [imm[12|10:5]| rs2| rs1|funct3|imm[4:1|11]|opcode]
        31          25 24 20 19 15 14 12 11        7 6    0

U-type: [        imm[31:12]           |  rd  |opcode]
        31                          12 11   7 6    0

J-type: [    imm[20|10:1|11|19:12]    |  rd  |opcode]
        31                          12 11   7 6    0
```

---

## 5.2 算术逻辑指令 (R-type)

### 5.2.1 指令列表

| 指令 | 格式 | 操作 | 说明 |
|-----|------|------|------|
| ADD  | R | rd = rs1 + rs2 | 加法 |
| SUB  | R | rd = rs1 - rs2 | 减法 |
| AND  | R | rd = rs1 & rs2 | 按位与 |
| OR   | R | rd = rs1 \| rs2 | 按位或 |
| XOR  | R | rd = rs1 ^ rs2 | 按位异或 |
| SLT  | R | rd = (rs1 < rs2) ? 1 : 0 | 有符号比较 |
| SLTU | R | rd = (rs1 < rs2) ? 1 : 0 | 无符号比较 |
| SLL  | R | rd = rs1 << rs2[4:0] | 逻辑左移 |
| SRL  | R | rd = rs1 >> rs2[4:0] | 逻辑右移 |
| SRA  | R | rd = rs1 >>> rs2[4:0] | 算术右移 |

### 5.2.2 指令编码

```
opcode = 0110011 (OP)

ADD:  funct7=0000000, funct3=000
SUB:  funct7=0100000, funct3=000
AND:  funct7=0000000, funct3=111
OR:   funct7=0000000, funct3=110
XOR:  funct7=0000000, funct3=100
SLT:  funct7=0000000, funct3=010
SLTU: funct7=0000000, funct3=011
SLL:  funct7=0000000, funct3=001
SRL:  funct7=0000000, funct3=101
SRA:  funct7=0100000, funct3=101
```

### 5.2.3 示例

```assembly
# 基本运算
add  x3, x1, x2      # x3 = x1 + x2
sub  x4, x5, x6      # x4 = x5 - x6
and  x7, x8, x9      # x7 = x8 & x9

# 移位操作
sll  x10, x11, x12   # x10 = x11 << x12[4:0]
srl  x13, x14, x15   # x13 = x14 >> x15[4:0] (逻辑右移)
sra  x16, x17, x18   # x16 = x17 >>> x18[4:0] (算术右移)

# 比较
slt  x19, x20, x21   # x19 = (x20 < x21) ? 1 : 0 (有符号)
sltu x22, x23, x24   # x22 = (x23 < x24) ? 1 : 0 (无符号)
```

---

## 5.3 立即数算术逻辑指令 (I-type)

### 5.3.1 指令列表

| 指令 | 格式 | 操作 | 说明 |
|-----|------|------|------|
| ADDI  | I | rd = rs1 + imm | 立即数加法 |
| ANDI  | I | rd = rs1 & imm | 立即数按位与 |
| ORI   | I | rd = rs1 \| imm | 立即数按位或 |
| XORI  | I | rd = rs1 ^ imm | 立即数按位异或 |
| SLTI  | I | rd = (rs1 < imm) ? 1 : 0 | 立即数有符号比较 |
| SLTIU | I | rd = (rs1 < imm) ? 1 : 0 | 立即数无符号比较 |
| SLLI  | I | rd = rs1 << shamt | 立即数逻辑左移 |
| SRLI  | I | rd = rs1 >> shamt | 立即数逻辑右移 |
| SRAI  | I | rd = rs1 >>> shamt | 立即数算术右移 |

### 5.3.2 指令编码

```
opcode = 0010011 (OP-IMM)

ADDI:  funct3=000
ANDI:  funct3=111
ORI:   funct3=110
XORI:  funct3=100
SLTI:  funct3=010
SLTIU: funct3=011
SLLI:  funct3=001, imm[11:5]=0000000, shamt=imm[4:0]
SRLI:  funct3=101, imm[11:5]=0000000, shamt=imm[4:0]
SRAI:  funct3=101, imm[11:5]=0100000, shamt=imm[4:0]
```

### 5.3.3 立即数扩展

12位立即数进行符号扩展到32位：
```verilog
imm = {{20{inst[31]}}, inst[31:20]};
```

### 5.3.4 示例

```assembly
# 基本运算
addi x1, x2, 100     # x1 = x2 + 100
andi x3, x4, 0xFF    # x3 = x4 & 0xFF (取低8位)
ori  x5, x6, 0x10    # x5 = x6 | 0x10
xori x7, x8, -1      # x7 = ~x8 (按位取反)

# 移位
slli x9, x10, 2      # x9 = x10 << 2 (乘以4)
srli x11, x12, 3     # x11 = x12 >> 3 (无符号除以8)
srai x13, x14, 4     # x13 = x14 >>> 4 (有符号除以16)

# 常用技巧
addi x1, x0, 10      # x1 = 10 (加载小立即数)
addi x2, x2, 0       # NOP (什么都不做)
```

---

## 5.4 Load指令 (I-type)

### 5.4.1 指令列表

| 指令 | 格式 | 操作 | 说明 |
|-----|------|------|------|
| LB  | I | rd = sext(Mem[rs1+imm][7:0]) | 加载字节(符号扩展) |
| LH  | I | rd = sext(Mem[rs1+imm][15:0]) | 加载半字(符号扩展) |
| LW  | I | rd = Mem[rs1+imm][31:0] | 加载字 |
| LBU | I | rd = zext(Mem[rs1+imm][7:0]) | 加载字节(零扩展) |
| LHU | I | rd = zext(Mem[rs1+imm][15:0]) | 加载半字(零扩展) |

### 5.4.2 指令编码

```
opcode = 0000011 (LOAD)

LB:  funct3=000
LH:  funct3=001
LW:  funct3=010
LBU: funct3=100
LHU: funct3=101
```

### 5.4.3 地址计算

```
有效地址 = rs1 + sign_extend(imm[11:0])
```

### 5.4.4 对齐要求

- **LB/LBU**: 无对齐要求
- **LH/LHU**: 地址必须2字节对齐 (addr[0] = 0)
- **LW**: 地址必须4字节对齐 (addr[1:0] = 00)

### 5.4.5 示例

```assembly
# 加载不同大小的数据
lb  x1, 0(x2)        # x1 = sign_extend(Mem[x2][7:0])
lh  x3, 4(x4)        # x3 = sign_extend(Mem[x4+4][15:0])
lw  x5, 8(x6)        # x5 = Mem[x6+8]

# 无符号加载
lbu x7, 0(x8)        # x7 = zero_extend(Mem[x8][7:0])
lhu x9, 2(x10)       # x9 = zero_extend(Mem[x10+2][15:0])

# 数组访问
# int array[10]; x10 = &array[0], x11 = i
slli x12, x11, 2     # x12 = i * 4
add  x12, x10, x12   # x12 = &array[i]
lw   x13, 0(x12)     # x13 = array[i]
```

---

## 5.5 Store指令 (S-type)

### 5.5.1 指令列表

| 指令 | 格式 | 操作 | 说明 |
|-----|------|------|------|
| SB | S | Mem[rs1+imm][7:0] = rs2[7:0] | 存储字节 |
| SH | S | Mem[rs1+imm][15:0] = rs2[15:0] | 存储半字 |
| SW | S | Mem[rs1+imm] = rs2 | 存储字 |

### 5.5.2 指令编码

```
opcode = 0100011 (STORE)

SB: funct3=000
SH: funct3=001
SW: funct3=010
```

### 5.5.3 立即数编码

S-type立即数分布在两个字段：
```verilog
imm = {{20{inst[31]}}, inst[31:25], inst[11:7]};
```

### 5.5.4 对齐要求

- **SB**: 无对齐要求
- **SH**: 地址必须2字节对齐 (addr[0] = 0)
- **SW**: 地址必须4字节对齐 (addr[1:0] = 00)

### 5.5.5 示例

```assembly
# 存储不同大小的数据
sb  x1, 0(x2)        # Mem[x2][7:0] = x1[7:0]
sh  x3, 4(x4)        # Mem[x4+4][15:0] = x3[15:0]
sw  x5, 8(x6)        # Mem[x6+8] = x5

# 数组赋值
# array[i] = value; x10 = &array[0], x11 = i, x12 = value
slli x13, x11, 2     # x13 = i * 4
add  x13, x10, x13   # x13 = &array[i]
sw   x12, 0(x13)     # array[i] = value
```

---

## 5.6 分支指令 (B-type)

### 5.6.1 指令列表

| 指令 | 格式 | 操作 | 说明 |
|-----|------|------|------|
| BEQ  | B | if (rs1 == rs2) PC += imm | 相等则跳转 |
| BNE  | B | if (rs1 != rs2) PC += imm | 不等则跳转 |
| BLT  | B | if (rs1 < rs2) PC += imm | 有符号小于则跳转 |
| BGE  | B | if (rs1 >= rs2) PC += imm | 有符号大于等于则跳转 |
| BLTU | B | if (rs1 < rs2) PC += imm | 无符号小于则跳转 |
| BGEU | B | if (rs1 >= rs2) PC += imm | 无符号大于等于则跳转 |

### 5.6.2 指令编码

```
opcode = 1100011 (BRANCH)

BEQ:  funct3=000
BNE:  funct3=001
BLT:  funct3=100
BGE:  funct3=101
BLTU: funct3=110
BGEU: funct3=111
```

### 5.6.3 立即数编码

B-type立即数是13位，最低位始终为0（2字节对齐）：
```verilog
imm = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
// 范围: -4096 ~ +4094 (±4KB)
```

### 5.6.4 分支目标计算

```
target_addr = PC + sign_extend(imm)
```

### 5.6.5 示例

```assembly
# 条件分支
beq  x1, x2, label   # if (x1 == x2) goto label
bne  x3, x4, label   # if (x3 != x4) goto label

# 有符号比较
blt  x5, x6, label   # if (x5 < x6) goto label (有符号)
bge  x7, x8, label   # if (x7 >= x8) goto label (有符号)

# 无符号比较
bltu x9, x10, label  # if (x9 < x10) goto label (无符号)
bgeu x11, x12, label # if (x11 >= x12) goto label (无符号)

# if-else结构
    bne  x1, x2, else_label
    # then分支
    addi x3, x3, 1
    beq  x0, x0, end_label
else_label:
    # else分支
    addi x3, x3, -1
end_label:
```

---

## 5.7 跳转指令

### 5.7.1 JAL (J-type)

**格式**: `jal rd, imm`

**操作**:
```
rd = PC + 4
PC = PC + sign_extend(imm)
```

**编码**:
```
opcode = 1101111 (JAL)

立即数编码 (21位，最低位为0):
imm = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0}
范围: -1MB ~ +1MB
```

**用途**:
- 函数调用
- 无条件跳转

**示例**:
```assembly
jal  x1, func        # 调用函数，返回地址存入x1 (ra)
jal  x0, label       # 无条件跳转，不保存返回地址
```

### 5.7.2 JALR (I-type)

**格式**: `jalr rd, rs1, imm`

**操作**:
```
rd = PC + 4
PC = (rs1 + sign_extend(imm)) & ~1
```

**编码**:
```
opcode = 1100111 (JALR)
funct3 = 000
```

**用途**:
- 函数返回
- 间接跳转
- switch-case语句
- 长距离跳转

**示例**:
```assembly
jalr x0, x1, 0       # 函数返回 (ret伪指令)
jalr x1, x2, 0       # 间接调用
jalr x0, x3, 100     # 跳转到x3+100
```

### 5.7.3 函数调用约定

```assembly
# 调用函数
caller:
    addi sp, sp, -16      # 分配栈空间
    sw   ra, 12(sp)       # 保存返回地址
    jal  ra, callee       # 调用函数
    lw   ra, 12(sp)       # 恢复返回地址
    addi sp, sp, 16       # 释放栈空间

# 函数返回
callee:
    # 函数体
    jalr x0, ra, 0        # 返回 (ret)
```

---

## 5.8 上位立即数指令 (U-type)

### 5.8.1 LUI (Load Upper Immediate)

**格式**: `lui rd, imm`

**操作**:
```
rd = imm << 12
```

**编码**:
```
opcode = 0110111 (LUI)
立即数: inst[31:12] (20位)
```

**用途**: 加载32位常数的高20位

**示例**:
```assembly
lui  x1, 0x12345      # x1 = 0x12345000
addi x1, x1, 0x678    # x1 = 0x12345678

# 加载32位地址
lui  x2, %hi(label)   # 高20位
addi x2, x2, %lo(label) # 低12位
```

### 5.8.2 AUIPC (Add Upper Immediate to PC)

**格式**: `auipc rd, imm`

**操作**:
```
rd = PC + (imm << 12)
```

**编码**:
```
opcode = 0010111 (AUIPC)
立即数: inst[31:12] (20位)
```

**用途**:
- PC相对寻址
- 位置无关代码(PIC)

**示例**:
```assembly
auipc x1, 0           # x1 = PC
auipc x2, %pcrel_hi(label)  # PC相对地址
lw    x3, %pcrel_lo(label)(x2)
```

---

## 5.9 系统指令

### 5.9.1 ECALL (Environment Call)

**格式**: `ecall`

**操作**: 触发环境调用异常

**编码**:
```
opcode = 1110011 (SYSTEM)
funct3 = 000
inst[31:20] = 0x000
```

**用途**:
- 系统调用
- 请求操作系统服务

**示例**:
```assembly
# Linux系统调用示例
li   a7, 93          # syscall number (exit)
li   a0, 0           # exit code
ecall                # 调用系统

# 输出字符串
li   a7, 64          # syscall number (write)
li   a0, 1           # fd = stdout
la   a1, str         # buffer
li   a2, 13          # length
ecall
```

**CPU行为**:
本设计中，ECALL指令会：
1. 在EX阶段检测到ECALL
2. 输出`ecall_exception`信号
3. 外部系统可以捕获此信号并处理

### 5.9.2 EBREAK (Breakpoint)

**格式**: `ebreak`

**操作**: 触发断点异常

**编码**:
```
opcode = 1110011 (SYSTEM)
funct3 = 000
inst[31:20] = 0x001
```

**用途**:
- 调试断点
- 程序停止点

**示例**:
```assembly
    addi x1, x1, 1
    ebreak           # 调试断点
    addi x2, x2, 1
```

**CPU行为**:
本设计中，EBREAK指令会：
1. 在EX阶段检测到EBREAK
2. 输出`ebreak_exception`信号
3. 调试器或外部系统可以处理此信号

---

## 5.10 FENCE指令

### 5.10.1 FENCE

**格式**: `fence pred, succ`

**操作**: 内存屏障，保证内存访问顺序

**编码**:
```
opcode = 0001111 (MISC-MEM)
funct3 = 000
```

**字段**:
```
inst[27:24] = pred (前序操作)
inst[23:20] = succ (后续操作)

位定义:
  bit 3: I (instruction)
  bit 2: O (output/store)
  bit 1: R (read/load)
  bit 0: W (write/store)
```

**本设计实现**:
在单核、顺序执行的处理器中，FENCE可以实现为NOP（空操作），因为：
- 没有乱序执行
- 没有多核一致性问题
- Load/Store已经按程序顺序执行

**示例**:
```assembly
fence rw, rw         # 完整内存屏障
fence w, w           # 写屏障
fence r, r           # 读屏障
```

---

## 5.11 伪指令

伪指令不是真实的硬件指令，而是汇编器将其转换为一条或多条真实指令。

### 5.11.1 常用伪指令

| 伪指令 | 真实指令 | 说明 |
|-------|---------|------|
| nop | addi x0, x0, 0 | 空操作 |
| mv rd, rs | addi rd, rs, 0 | 寄存器传送 |
| not rd, rs | xori rd, rs, -1 | 按位取反 |
| neg rd, rs | sub rd, x0, rs | 取负 |
| li rd, imm | lui + addi | 加载立即数 |
| la rd, label | auipc + addi | 加载地址 |
| j offset | jal x0, offset | 无条件跳转 |
| jr rs | jalr x0, rs, 0 | 间接跳转 |
| ret | jalr x0, ra, 0 | 函数返回 |
| call offset | auipc + jalr | 函数调用 |

### 5.11.2 分支伪指令

| 伪指令 | 真实指令 | 说明 |
|-------|---------|------|
| beqz rs, offset | beq rs, x0, offset | 等于0跳转 |
| bnez rs, offset | bne rs, x0, offset | 不等于0跳转 |
| blez rs, offset | bge x0, rs, offset | 小于等于0跳转 |
| bgez rs, offset | bge rs, x0, offset | 大于等于0跳转 |
| bltz rs, offset | blt rs, x0, offset | 小于0跳转 |
| bgtz rs, offset | blt x0, rs, offset | 大于0跳转 |
| bgt rs, rt, offset | blt rt, rs, offset | 大于跳转 |
| ble rs, rt, offset | bge rt, rs, offset | 小于等于跳转 |
| bgtu rs, rt, offset | bltu rt, rs, offset | 无符号大于跳转 |
| bleu rs, rt, offset | bgeu rt, rs, offset | 无符号小于等于跳转 |

### 5.11.3 比较伪指令

| 伪指令 | 真实指令 | 说明 |
|-------|---------|------|
| seqz rd, rs | sltiu rd, rs, 1 | 等于0置位 |
| snez rd, rs | sltu rd, x0, rs | 不等于0置位 |
| sltz rd, rs | slt rd, rs, x0 | 小于0置位 |
| sgtz rd, rs | slt rd, x0, rs | 大于0置位 |

---

## 5.12 指令编码总表

### 5.12.1 按Opcode分类

| Opcode | 助记符 | 指令类型 |
|--------|-------|---------|
| 0110111 | LUI | U-type |
| 0010111 | AUIPC | U-type |
| 1101111 | JAL | J-type |
| 1100111 | JALR | I-type |
| 1100011 | BRANCH | B-type |
| 0000011 | LOAD | I-type |
| 0100011 | STORE | S-type |
| 0010011 | OP-IMM | I-type |
| 0110011 | OP | R-type |
| 0001111 | FENCE | I-type |
| 1110011 | SYSTEM | I-type |

### 5.12.2 完整指令编码表

```
指令      opcode   funct3  funct7/imm   格式
--------------------------------------------------
# 算术逻辑 (R-type, opcode=0110011)
ADD       0110011  000     0000000      R
SUB       0110011  000     0100000      R
SLL       0110011  001     0000000      R
SLT       0110011  010     0000000      R
SLTU      0110011  011     0000000      R
XOR       0110011  100     0000000      R
SRL       0110011  101     0000000      R
SRA       0110011  101     0100000      R
OR        0110011  110     0000000      R
AND       0110011  111     0000000      R

# 立即数运算 (I-type, opcode=0010011)
ADDI      0010011  000     -            I
SLTI      0010011  010     -            I
SLTIU     0010011  011     -            I
XORI      0010011  100     -            I
ORI       0010011  110     -            I
ANDI      0010011  111     -            I
SLLI      0010011  001     0000000      I
SRLI      0010011  101     0000000      I
SRAI      0010011  101     0100000      I

# Load (I-type, opcode=0000011)
LB        0000011  000     -            I
LH        0000011  001     -            I
LW        0000011  010     -            I
LBU       0000011  100     -            I
LHU       0000011  101     -            I

# Store (S-type, opcode=0100011)
SB        0100011  000     -            S
SH        0100011  001     -            S
SW        0100011  010     -            S

# 分支 (B-type, opcode=1100011)
BEQ       1100011  000     -            B
BNE       1100011  001     -            B
BLT       1100011  100     -            B
BGE       1100011  101     -            B
BLTU      1100011  110     -            B
BGEU      1100011  111     -            B

# 跳转
JAL       1101111  -       -            J
JALR      1100111  000     -            I

# 上位立即数
LUI       0110111  -       -            U
AUIPC     0010111  -       -            U

# 系统
FENCE     0001111  000     -            I
ECALL     1110011  000     000000000000 I
EBREAK    1110011  000     000000000001 I
```

---

## 5.13 指令测试用例

### 5.13.1 基础测试

```assembly
.section .text
.globl _start

_start:
    # 测试算术运算
    addi x1, x0, 10      # x1 = 10
    addi x2, x0, 5       # x2 = 5
    add  x3, x1, x2      # x3 = 15
    sub  x4, x1, x2      # x4 = 5

    # 测试逻辑运算
    ori  x5, x0, 0xFF    # x5 = 0xFF
    andi x6, x5, 0x0F    # x6 = 0x0F
    xori x7, x5, 0xFF    # x7 = 0x00

    # 测试移位
    slli x8, x1, 2       # x8 = 40
    srli x9, x8, 1       # x9 = 20

    # 测试比较
    slt  x10, x2, x1     # x10 = 1 (5 < 10)
    sltu x11, x1, x2     # x11 = 0 (10 >= 5)
```

### 5.13.2 访存测试

```assembly
    # 准备数据
    lui  x12, 0x10000    # x12 = 基地址
    addi x13, x0, 0xAB   # x13 = 0xAB

    # 存储测试
    sb   x13, 0(x12)     # 存储字节
    sh   x13, 4(x12)     # 存储半字
    sw   x13, 8(x12)     # 存储字

    # 加载测试
    lb   x14, 0(x12)     # 加载字节(符号扩展)
    lbu  x15, 0(x12)     # 加载字节(零扩展)
    lh   x16, 4(x12)     # 加载半字(符号扩展)
    lhu  x17, 4(x12)     # 加载半字(零扩展)
    lw   x18, 8(x12)     # 加载字
```

### 5.13.3 分支跳转测试

```assembly
    # 分支测试
    addi x19, x0, 10
    addi x20, x0, 20

    beq  x19, x19, br1   # 跳转
    addi x21, x0, 1      # 不执行
br1:
    bne  x19, x20, br2   # 跳转
    addi x21, x0, 2      # 不执行
br2:
    blt  x19, x20, br3   # 跳转 (10 < 20)
    addi x21, x0, 3      # 不执行
br3:
    # 函数调用测试
    jal  x1, func        # 调用函数
    addi x22, x0, 100    # 返回后执行

func:
    addi x23, x0, 200
    jalr x0, x1, 0       # 返回
```

---

[← 上一章: 五级流水线详细设计](./04_pipeline_design.md) | [下一章: 流水线冒险处理 →](./06_hazard_handling.md)
