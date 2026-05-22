# 第4章 五级流水线详细设计

## 4.1 IF (Instruction Fetch) 取指阶段

### 4.1.1 功能描述

IF阶段负责从指令存储器读取指令，是流水线的第一级。主要功能包括：
- 根据PC值通过AXI接口从指令存储器取指令
- 默认情况下PC+4，顺序取指
- 响应分支/跳转，更新PC
- 处理指令地址未对齐异常

### 4.1.2 主要信号

```verilog
// 输入信号
input         clk,
input         rst_n,
input  [31:0] branch_target,      // 分支目标地址
input         branch_taken,       // 分支是否跳转
input  [31:0] jump_target,        // 跳转目标地址
input         jump,               // 跳转信号 (来自ID或EX阶段)
input         stall_if,           // IF流水线停顿信号
input         stall_id,           // ID流水线停顿信号 (用于Skid Buffer控制)
input         flush_if,           // 流水线冲刷信号

// AXI指令总线
output [31:0] i_axi_araddr,       // 读地址
output [2:0]  i_axi_arprot,       // 保护类型
output        i_axi_arvalid,      // 地址有效
input         i_axi_arready,      // 地址就绪
input  [31:0] i_axi_rdata,        // 读数据
input  [1:0]  i_axi_rresp,        // 响应
input         i_axi_rvalid,       // 数据有效
output        i_axi_rready,       // 读取就绪

// 输出到IF/ID流水线寄存器
output [31:0] pc_if,              // 当前PC
output [31:0] pc_plus_4_if,       // PC+4
output [31:0] instruction_if,     // 取出的指令
output        if_valid,           // 有效位

// 异常输出
output        inst_addr_misaligned // 指令地址未对齐
```

### 4.1.3 PC更新逻辑

```verilog
// PC寄存器
reg [31:0] pc_reg;

// 下一个PC计算
wire [31:0] pc_next;
wire [31:0] pc_plus_4 = pc_reg + 4;

always @(*) begin
  if (jump) begin
    pc_next = jump_target;              // 跳转(JAL/JALR)
  end else if (branch_taken) begin
    pc_next = branch_target;            // 分支跳转
  end else if (btb_pred_taken) begin
    pc_next = btb_pred_target;          // BTB预测：分支跳转
  end else if (stall_if) begin
    pc_next = pc_reg;                   // 停顿，保持PC
  end else begin
    pc_next = pc_plus_4;                // 正常递增
  end
end

// PC更新
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    pc_reg <= RESET_VECTOR;             // 复位到复位向量
  end else begin
    pc_reg <= pc_next;
  end
end
```

### 4.1.4 分支预测（可选优化）

#### BTB查询

IF阶段中，分支目标缓冲（BTB）的查询是纯组合逻辑：

```verilog
// BTB索引和标签提取
wire [3:0]  btb_idx  = pc_reg[3:0];           // 直接用低4位
wire [27:0] btb_tag  = pc_reg[31:4];          // 用高28位作为tag

// BTB查询（组合逻辑）
wire btb_hit = btb_valid[btb_idx] && (btb_tag_array[btb_idx] == btb_tag);

// 预测结果
wire btb_pred_taken = btb_hit && btb_pred[btb_idx][1];  // pred[1]=1表示taken
wire [31:0] btb_pred_target = btb_hit ? btb_target[btb_idx] : 32'h0;
```

#### PC选择优先级

```verilog
// PC优先级（按顺序）：
// 1. jump（ID阶段早期跳转）
// 2. branch_taken（EX阶段确认的分支跳转）
// 3. btb_pred_taken（IF阶段BTB预测）
// 4. stall_if（流水线停顿）
// 5. 默认PC+4（顺序执行）
```

#### IF/ID流水线寄存器扩展

分支预测的预测结果通过IF/ID流水线寄存器传递到ID和EX阶段用于验证：

```verilog
reg        if_id_pred_taken;              // IF阶段预测结果
reg [31:0] if_id_pred_target;             // IF阶段预测目标（用于验证）
```

### 4.1.5 指令地址未对齐检测

```verilog
// 检测PC是否4字节对齐
assign inst_addr_misaligned = (pc_reg[1:0] != 2'b00);
```

### 4.1.6 全流水线AXI接口

IF Stage采用全流水线AXI接口，支持多个请求同时在途：

**地址FIFO**: 深度为4，跟踪已发出但未收到响应的地址请求。

```verilog
// AXI读地址通道：持续发送地址（只要不stall且FIFO不满）
assign i_axi_araddr  = pc_reg;
assign i_axi_arprot  = 3'b000;
assign i_axi_arvalid = !stall_if && !flush_if && !fifo_full;

// AXI读数据通道：back-pressure控制
assign i_axi_rready  = (pending_discard != 0) ? 1'b1 :  // 快速丢弃过期响应
                       (!stall_id) ? 1'b1 :              // ID未停顿则接收
                       (!skid_has_data && !skid_discard); // Skid空闲则接收
```

**Skid Buffer**: 当IF/ID流水线停顿时，暂存AXI返回的指令数据，防止数据丢失。

**跳转/分支处理**: 发生跳转后，已在途的AXI响应通过 `pending_discard` 计数器标记为过期，到达后直接丢弃，不进入流水线。

### 4.1.7 IF/ID流水线寄存器

IF/ID寄存器在独立的 `if_id_regs` 模块中实现，支持 stall 和 flush：

```verilog
// 寄存器字段
reg [31:0] if_id_pc;          // 当前PC
reg [31:0] if_id_pc_plus_4;   // PC+4
reg [31:0] if_id_inst;        // 指令
reg        if_id_valid;       // 有效位

// 控制逻辑
// - flush_if: 清零所有字段，插入气泡
// - stall_id: 保持寄存器内容不变
```

---

## 4.2 ID (Instruction Decode) 译码阶段

### 4.2.1 功能描述

ID阶段负责指令译码和寄存器读取，主要功能包括：
- 解析指令格式和操作码
- 读取源寄存器rs1, rs2
- 生成立即数
- 生成各种控制信号
- 检测非法指令

### 4.2.2 主要信号

```verilog
// 从IF阶段输入
input  [31:0] if_id_pc,
input  [31:0] if_id_inst,
input         if_id_valid,

// 寄存器堆读取
output [4:0]  rs1_addr,
output [4:0]  rs2_addr,
input  [31:0] rs1_data,           // 从寄存器堆读取（支持内部前递）
input  [31:0] rs2_data,

// 输出控制信号
output [4:0]  rd_addr,
output [31:0] imm,
output [3:0]  alu_op,
output        alu_src,
output        mem_read,
output        mem_write,
output [2:0]  mem_size,
output        mem_unsigned,
output        reg_write,
output [1:0]  reg_src,
output        branch,
output        jump,
output        ecall,
output        ebreak,

// 早期跳转信号 (ID阶段计算)
output        jump_id,            // JAL/JALR 在ID阶段触发跳转
output [31:0] jump_target_id,     // 跳转目标地址
output        jalr_id,            // JALR标志 (用于冒险检测)

// 异常输出
output        illegal_inst
```

### 4.2.3 指令字段提取

```verilog
wire [6:0] opcode = if_id_inst[6:0];
wire [4:0] rd     = if_id_inst[11:7];
wire [2:0] funct3 = if_id_inst[14:12];
wire [4:0] rs1    = if_id_inst[19:15];
wire [4:0] rs2    = if_id_inst[24:20];
wire [6:0] funct7 = if_id_inst[31:25];

assign rs1_addr = rs1;
assign rs2_addr = rs2;
```

### 4.2.4 指令类型识别

```verilog
// Opcode定义
parameter OP_LUI    = 7'b0110111;
parameter OP_AUIPC  = 7'b0010111;
parameter OP_JAL    = 7'b1101111;
parameter OP_JALR   = 7'b1100111;
parameter OP_BRANCH = 7'b1100011;
parameter OP_LOAD   = 7'b0000011;
parameter OP_STORE  = 7'b0100011;
parameter OP_IMM    = 7'b0010011;
parameter OP_REG    = 7'b0110011;
parameter OP_FENCE  = 7'b0001111;
parameter OP_SYSTEM = 7'b1110011;

// 指令类型
wire is_lui    = (opcode == OP_LUI);
wire is_auipc  = (opcode == OP_AUIPC);
wire is_jal    = (opcode == OP_JAL);
wire is_jalr   = (opcode == OP_JALR);
wire is_branch = (opcode == OP_BRANCH);
wire is_load   = (opcode == OP_LOAD);
wire is_store  = (opcode == OP_STORE);
wire is_imm    = (opcode == OP_IMM);
wire is_reg    = (opcode == OP_REG);
wire is_fence  = (opcode == OP_FENCE);
wire is_system = (opcode == OP_SYSTEM);

// ECALL/EBREAK识别
wire is_ecall  = is_system && (funct3 == 3'b000) && (if_id_inst[31:20] == 12'h000);
wire is_ebreak = is_system && (funct3 == 3'b000) && (if_id_inst[31:20] == 12'h001);
```

### 4.2.5 立即数生成

```verilog
reg [31:0] imm;

always @(*) begin
  case (1'b1)
    is_imm, is_load, is_jalr: begin
      // I-type
      imm = {{20{if_id_inst[31]}}, if_id_inst[31:20]};
    end
    is_store: begin
      // S-type
      imm = {{20{if_id_inst[31]}}, if_id_inst[31:25], if_id_inst[11:7]};
    end
    is_branch: begin
      // B-type
      imm = {{19{if_id_inst[31]}}, if_id_inst[31], if_id_inst[7],
             if_id_inst[30:25], if_id_inst[11:8], 1'b0};
    end
    is_lui, is_auipc: begin
      // U-type
      imm = {if_id_inst[31:12], 12'b0};
    end
    is_jal: begin
      // J-type
      imm = {{11{if_id_inst[31]}}, if_id_inst[31], if_id_inst[19:12],
             if_id_inst[20], if_id_inst[30:21], 1'b0};
    end
    default: begin
      imm = 32'b0;
    end
  endcase
end
```

### 4.2.6 控制信号生成

```verilog
// 寄存器写使能
wire reg_write = is_lui | is_auipc | is_jal | is_jalr |
                 is_load | is_imm | is_reg;

// ALU源选择 (0=rs2, 1=imm)
wire alu_src = is_imm | is_load | is_store | is_lui | is_auipc;

// 写回数据源选择
// 00: ALU结果
// 01: 存储器数据
// 10: PC+4
reg [1:0] reg_src;
always @(*) begin
  if (is_load)
    reg_src = 2'b01;                    // 从存储器
  else if (is_jal || is_jalr)
    reg_src = 2'b10;                    // PC+4
  else
    reg_src = 2'b00;                    // ALU结果
end

// 访存控制
wire mem_read  = is_load;
wire mem_write = is_store;

// 访存大小和类型
reg [2:0] mem_size;
reg       mem_unsigned;
always @(*) begin
  case (funct3)
    3'b000: begin mem_size = 3'b000; mem_unsigned = 1'b0; end  // LB/SB
    3'b001: begin mem_size = 3'b001; mem_unsigned = 1'b0; end  // LH/SH
    3'b010: begin mem_size = 3'b010; mem_unsigned = 1'b0; end  // LW/SW
    3'b100: begin mem_size = 3'b000; mem_unsigned = 1'b1; end  // LBU
    3'b101: begin mem_size = 3'b001; mem_unsigned = 1'b1; end  // LHU
    default: begin mem_size = 3'b010; mem_unsigned = 1'b0; end
  endcase
end
```

### 4.2.7 ALU操作码生成

```verilog
reg [3:0] alu_op;

always @(*) begin
  case (1'b1)
    is_lui: begin
      alu_op = 4'b0000;                 // 直接传递立即数 (可用ADD 0+imm)
    end
    is_auipc: begin
      alu_op = 4'b0000;                 // ADD (PC + imm)
    end
    is_branch: begin
      case (funct3)
        3'b000: alu_op = 4'b1010;       // BEQ: 相等比较
        3'b001: alu_op = 4'b1011;       // BNE: 不等比较
        3'b100: alu_op = 4'b1100;       // BLT: 有符号小于
        3'b101: alu_op = 4'b1101;       // BGE: 有符号大于等于
        3'b110: alu_op = 4'b1110;       // BLTU: 无符号小于
        3'b111: alu_op = 4'b1111;       // BGEU: 无符号大于等于
        default: alu_op = 4'b0000;
      endcase
    end
    is_load, is_store, is_jalr: begin
      alu_op = 4'b0000;                 // ADD (计算地址)
    end
    is_imm, is_reg: begin
      case (funct3)
        3'b000: begin
          if (is_reg && funct7[5])
            alu_op = 4'b0001;           // SUB
          else
            alu_op = 4'b0000;           // ADD/ADDI
        end
        3'b001: alu_op = 4'b0101;       // SLL/SLLI
        3'b010: alu_op = 4'b1000;       // SLT/SLTI
        3'b011: alu_op = 4'b1001;       // SLTU/SLTIU
        3'b100: alu_op = 4'b0100;       // XOR/XORI
        3'b101: begin
          if (funct7[5])
            alu_op = 4'b0111;           // SRA/SRAI
          else
            alu_op = 4'b0110;           // SRL/SRLI
        end
        3'b110: alu_op = 4'b0011;       // OR/ORI
        3'b111: alu_op = 4'b0010;       // AND/ANDI
        default: alu_op = 4'b0000;
      endcase
    end
    default: begin
      alu_op = 4'b0000;
    end
  endcase
end
```

### 4.2.8 非法指令检测

```verilog
// 检测非法指令
wire valid_opcode = is_lui | is_auipc | is_jal | is_jalr |
                    is_branch | is_load | is_store | is_imm |
                    is_reg | is_fence | is_ecall | is_ebreak;

// 对于寄存器操作，检查funct7
wire valid_funct7 = !is_reg || (funct7 == 7'b0000000) ||
                    (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101));

assign illegal_inst = if_id_valid && (!valid_opcode || !valid_funct7);
```

### 4.2.9 ID/EX流水线寄存器

```verilog
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    id_ex_pc          <= 32'h0;
    id_ex_pc_plus_4   <= 32'h0;
    id_ex_rs1_data    <= 32'h0;
    id_ex_rs2_data    <= 32'h0;
    id_ex_imm         <= 32'h0;
    id_ex_rs1_addr    <= 5'h0;
    id_ex_rs2_addr    <= 5'h0;
    id_ex_rd_addr     <= 5'h0;
    id_ex_alu_op      <= 4'h0;
    id_ex_alu_src     <= 1'b0;
    id_ex_mem_read    <= 1'b0;
    id_ex_mem_write   <= 1'b0;
    id_ex_mem_size    <= 3'b0;
    id_ex_mem_unsigned <= 1'b0;
    id_ex_reg_write   <= 1'b0;
    id_ex_reg_src     <= 2'b0;
    id_ex_branch      <= 1'b0;
    id_ex_jump        <= 1'b0;
    id_ex_ecall       <= 1'b0;
    id_ex_ebreak      <= 1'b0;
    id_ex_valid       <= 1'b0;
  end else if (flush_id) begin
    // 插入气泡
    id_ex_pc          <= 32'h0;
    id_ex_pc_plus_4   <= 32'h0;
    id_ex_rs1_data    <= 32'h0;
    id_ex_rs2_data    <= 32'h0;
    id_ex_imm         <= 32'h0;
    id_ex_rs1_addr    <= 5'h0;
    id_ex_rs2_addr    <= 5'h0;
    id_ex_rd_addr     <= 5'h0;
    id_ex_alu_op      <= 4'h0;
    id_ex_alu_src     <= 1'b0;
    id_ex_mem_read    <= 1'b0;
    id_ex_mem_write   <= 1'b0;
    id_ex_mem_size    <= 3'b0;
    id_ex_mem_unsigned <= 1'b0;
    id_ex_reg_write   <= 1'b0;
    id_ex_reg_src     <= 2'b0;
    id_ex_branch      <= 1'b0;
    id_ex_jump        <= 1'b0;
    id_ex_ecall       <= 1'b0;
    id_ex_ebreak      <= 1'b0;
    id_ex_valid       <= 1'b0;
  end else if (!stall_id) begin
    id_ex_pc          <= if_id_pc;
    id_ex_pc_plus_4   <= if_id_pc_plus_4;
    id_ex_rs1_data    <= rs1_data;
    id_ex_rs2_data    <= rs2_data;
    id_ex_imm         <= imm;
    id_ex_rs1_addr    <= rs1;
    id_ex_rs2_addr    <= rs2;
    id_ex_rd_addr     <= rd;
    id_ex_alu_op      <= alu_op;
    id_ex_alu_src     <= alu_src;
    id_ex_mem_read    <= mem_read;
    id_ex_mem_write   <= mem_write;
    id_ex_mem_size    <= mem_size;
    id_ex_mem_unsigned <= mem_unsigned;
    id_ex_reg_write   <= reg_write;
    id_ex_reg_src     <= reg_src;
    id_ex_branch      <= is_branch;
    id_ex_jump        <= is_jal | is_jalr;
    id_ex_ecall       <= is_ecall;
    id_ex_ebreak      <= is_ebreak;
    id_ex_valid       <= if_id_valid && !illegal_inst;
  end
end
```

### 4.2.10 早期跳转计算 (ID Stage Early Jump)

JAL 和 JALR 指令在 ID 阶段直接计算跳转目标并更新 PC，不需要等到 EX 阶段。这将跳转惩罚从 2 周期降低到 1 周期。

```verilog
// JAL: 目标 = PC + 符号扩展(imm_j)
if (opcode == OP_JAL) begin
    jump_id        = 1'b1;
    jump_target_id = pc + imm_j;
    jalr_id        = 1'b0;
end

// JALR: 目标 = (rs1 + 符号扩展(imm_i)) & ~1
// rs1_data 由寄存器堆内部前递提供最新值
if (opcode == OP_JALR) begin
    jump_id        = 1'b1;
    jump_target_id = (rs1_data + imm_i) & 32'hFFFF_FFFE;
    jalr_id        = 1'b1;  // 用于冒险检测
end
```

**注意**: 若 JALR 的 rs1 存在数据冒险（写指令正在 EX 或 MEM 阶段），冒险检测单元会插入 stall，直至 rs1 数据通过寄存器堆前递可用。

---

## 4.3 EX (Execute) 执行阶段

### 4.3.1 功能描述

EX阶段执行算术逻辑运算，主要功能包括：
- 执行ALU运算
- 计算分支目标地址
- 判断分支条件
- 处理数据前递
- 输出ECALL/EBREAK信号

### 4.3.2 主要信号

```verilog
// 从ID阶段输入
input  [31:0] id_ex_pc,
input  [31:0] id_ex_pc_plus_4,
input  [31:0] id_ex_rs1_data,
input  [31:0] id_ex_rs2_data,
input  [31:0] id_ex_imm,
input  [4:0]  id_ex_rs1_addr,
input  [4:0]  id_ex_rs2_addr,
input  [4:0]  id_ex_rd_addr,
input  [3:0]  id_ex_alu_op,
input         id_ex_alu_src,
input         id_ex_branch,
input         id_ex_jump,

// 数据前递
input  [1:0]  forward_a,          // rs1前递控制
input  [1:0]  forward_b,          // rs2前递控制
input  [31:0] ex_mem_alu_result,  // 从EX/MEM阶段前递 (10)
input  [31:0] wb_data,            // 从WB阶段前递 (01)

// 分支/跳转控制输出
output [31:0] branch_target,
output        branch_taken,
output [31:0] jump_target,
output        jump,

// ALU结果
output [31:0] alu_result
```

### 4.3.3 数据前递多路选择器

```verilog
// rs1数据前递
reg [31:0] alu_in1;
always @(*) begin
  case (forward_a)
    2'b00: alu_in1 = id_ex_rs1_data;    // 无前递
    2'b01: alu_in1 = wb_data;           // 从WB阶段前递
    2'b10: alu_in1 = ex_mem_alu_result; // 从EX/MEM阶段前递
    default: alu_in1 = id_ex_rs1_data;
  endcase
end

// rs2数据前递
reg [31:0] rs2_data_forwarded;
always @(*) begin
  case (forward_b)
    2'b00: rs2_data_forwarded = id_ex_rs2_data;
    2'b01: rs2_data_forwarded = wb_data;
    2'b10: rs2_data_forwarded = ex_mem_alu_result;
    default: rs2_data_forwarded = id_ex_rs2_data;
  endcase
end

// ALU第二操作数选择
wire [31:0] alu_in2 = id_ex_alu_src ? id_ex_imm : rs2_data_forwarded;
```

### 4.3.4 ALU实现

```verilog
reg [31:0] alu_result;
reg        alu_zero;

always @(*) begin
  case (id_ex_alu_op)
    4'b0000: begin  // ADD
      alu_result = alu_in1 + alu_in2;
      alu_zero = (alu_result == 32'b0);
    end
    4'b0001: begin  // SUB
      alu_result = alu_in1 - alu_in2;
      alu_zero = (alu_result == 32'b0);
    end
    4'b0010: begin  // AND
      alu_result = alu_in1 & alu_in2;
      alu_zero = (alu_result == 32'b0);
    end
    4'b0011: begin  // OR
      alu_result = alu_in1 | alu_in2;
      alu_zero = (alu_result == 32'b0);
    end
    4'b0100: begin  // XOR
      alu_result = alu_in1 ^ alu_in2;
      alu_zero = (alu_result == 32'b0);
    end
    4'b0101: begin  // SLL
      alu_result = alu_in1 << alu_in2[4:0];
      alu_zero = (alu_result == 32'b0);
    end
    4'b0110: begin  // SRL
      alu_result = alu_in1 >> alu_in2[4:0];
      alu_zero = (alu_result == 32'b0);
    end
    4'b0111: begin  // SRA
      alu_result = $signed(alu_in1) >>> alu_in2[4:0];
      alu_zero = (alu_result == 32'b0);
    end
    4'b1000: begin  // SLT
      alu_result = ($signed(alu_in1) < $signed(alu_in2)) ? 32'b1 : 32'b0;
      alu_zero = (alu_result == 32'b0);
    end
    4'b1001: begin  // SLTU
      alu_result = (alu_in1 < alu_in2) ? 32'b1 : 32'b0;
      alu_zero = (alu_result == 32'b0);
    end
    4'b1010: begin  // EQ (for BEQ)
      alu_result = 32'b0;
      alu_zero = (alu_in1 == alu_in2);
    end
    4'b1011: begin  // NE (for BNE)
      alu_result = 32'b0;
      alu_zero = (alu_in1 != alu_in2);
    end
    4'b1100: begin  // LT (for BLT)
      alu_result = 32'b0;
      alu_zero = ($signed(alu_in1) < $signed(alu_in2));
    end
    4'b1101: begin  // GE (for BGE)
      alu_result = 32'b0;
      alu_zero = ($signed(alu_in1) >= $signed(alu_in2));
    end
    4'b1110: begin  // LTU (for BLTU)
      alu_result = 32'b0;
      alu_zero = (alu_in1 < alu_in2);
    end
    4'b1111: begin  // GEU (for BGEU)
      alu_result = 32'b0;
      alu_zero = (alu_in1 >= alu_in2);
    end
    default: begin
      alu_result = 32'b0;
      alu_zero = 1'b0;
    end
  endcase
end
```

### 4.3.5 分支和跳转处理

```verilog
// 分支目标地址
assign branch_target = id_ex_pc + id_ex_imm;

// 分支判断（由ALU比较结果决定）
assign branch_taken = id_ex_branch && alu_zero && id_ex_valid;

// EX阶段跳转（id_ex_jump在id_ex_regs中保留，用于JALR退化情况）
// JAL/JALR 主要在ID阶段已完成跳转，EX阶段 jump 信号一般为0
assign jump = id_ex_jump && id_ex_valid;
assign jump_target = (id_ex_pc + id_ex_imm);  // 仅作备份
```

### 4.3.6 BTB更新（分支预测优化）

当分支指令在EX阶段完成时，比对预测结果并更新BTB：

```verilog
// BTB更新逻辑（时序逻辑，每周期一次）
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    // BTB初始化（全部无效）
  end else if (id_ex_branch && id_ex_valid) begin
    // 分支确认

    // 计算实际结果
    wire actual_taken   = branch_taken;  // 从4.3.5的 branch_taken
    wire [31:0] actual_target = branch_target;  // 从4.3.5的 branch_target

    // 预测失败检测
    wire pred_mismatch = (if_id_pred_taken != actual_taken) ||
                         (if_id_pred_taken && if_id_pred_target != actual_target);

    if (pred_mismatch) begin
      // 预测错误，冲刷流水线
      flush_if = 1'b1;
      flush_id = 1'b1;
    end

    // 提取PC的BTB索引和tag
    wire [3:0]  btb_idx = id_ex_pc[3:0];
    wire [27:0] btb_tag = id_ex_pc[31:4];

    // 更新BTB条目
    btb_valid[btb_idx]  <= 1'b1;
    btb_tag_array[btb_idx] <= btb_tag;

    if (actual_taken) begin
      btb_target[btb_idx] <= actual_target;
    end

    // 2-bit饱和计数器更新
    case (btb_pred[btb_idx])
      2'b11: if (!actual_taken) btb_pred[btb_idx] <= 2'b10;  // Strongly taken -> Weakly taken
      2'b10: if (!actual_taken) btb_pred[btb_idx] <= 2'b01;  // Weakly taken -> Weakly not taken
      2'b01: if (actual_taken)  btb_pred[btb_idx] <= 2'b10;  // Weakly not taken -> Weakly taken
      2'b00: if (actual_taken)  btb_pred[btb_idx] <= 2'b01;  // Strongly not taken -> Weakly not taken
    endcase
  end
end
```

### 4.3.7 ECALL/EBREAK信号输出

ECALL/EBREAK 信号在 ID/EX 寄存器传递，在顶层模块（riscv32i_cpu）中直接赋值输出：

```verilog
// 顶层模块中
assign ecall_exception  = id_ex_ecall  && id_ex_valid;
assign ebreak_exception = id_ex_ebreak && id_ex_valid;
```

### 4.3.8 EX/MEM流水线寄存器

```verilog
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    ex_mem_alu_result   <= 32'h0;
    ex_mem_rs2_data     <= 32'h0;
    ex_mem_rd_addr      <= 5'h0;
    ex_mem_mem_read     <= 1'b0;
    ex_mem_mem_write    <= 1'b0;
    ex_mem_mem_size     <= 3'b0;
    ex_mem_mem_unsigned <= 1'b0;
    ex_mem_reg_write    <= 1'b0;
    ex_mem_reg_src      <= 2'b0;
    ex_mem_valid        <= 1'b0;
  end else if (flush_ex) begin
    ex_mem_alu_result   <= 32'h0;
    ex_mem_rs2_data     <= 32'h0;
    ex_mem_rd_addr      <= 5'h0;
    ex_mem_mem_read     <= 1'b0;
    ex_mem_mem_write    <= 1'b0;
    ex_mem_mem_size     <= 3'b0;
    ex_mem_mem_unsigned <= 1'b0;
    ex_mem_reg_write    <= 1'b0;
    ex_mem_reg_src      <= 2'b0;
    ex_mem_valid        <= 1'b0;
  end else begin
    ex_mem_alu_result   <= alu_result;
    ex_mem_rs2_data     <= rs2_data_forwarded;
    ex_mem_rd_addr      <= id_ex_rd_addr;
    ex_mem_mem_read     <= id_ex_mem_read;
    ex_mem_mem_write    <= id_ex_mem_write;
    ex_mem_mem_size     <= id_ex_mem_size;
    ex_mem_mem_unsigned <= id_ex_mem_unsigned;
    ex_mem_reg_write    <= id_ex_reg_write;
    ex_mem_reg_src      <= id_ex_reg_src;
    ex_mem_valid        <= id_ex_valid;
  end
end
```

---

## 4.4 MEM (Memory Access) 访存阶段

### 4.4.1 功能描述

MEM阶段负责数据存储器访问，主要功能包括：
- 执行Load/Store指令的数据访问
- 处理不同数据宽度(byte, half-word, word)
- 通过AXI接口与数据存储器交互
- 检测访存地址未对齐异常

### 4.4.2 主要信号

```verilog
// 从EX阶段输入
input  [31:0] ex_mem_alu_result,      // 计算的地址或ALU结果
input  [31:0] ex_mem_rs2_data,        // 要存储的数据
input  [4:0]  ex_mem_rd_addr,
input         ex_mem_mem_read,
input         ex_mem_mem_write,
input  [2:0]  ex_mem_mem_size,
input         ex_mem_mem_unsigned,
input         ex_mem_reg_write,
input  [1:0]  ex_mem_reg_src,
input         ex_mem_valid,

// AXI数据总线 - 读通道
output [31:0] d_axi_araddr,
output [2:0]  d_axi_arprot,
output        d_axi_arvalid,
input         d_axi_arready,
input  [31:0] d_axi_rdata,
input  [1:0]  d_axi_rresp,
input         d_axi_rvalid,
output        d_axi_rready,

// AXI数据总线 - 写通道
output [31:0] d_axi_awaddr,
output [2:0]  d_axi_awprot,
output        d_axi_awvalid,
input         d_axi_awready,
output [31:0] d_axi_wdata,
output [3:0]  d_axi_wstrb,
output        d_axi_wvalid,
input         d_axi_wready,
input  [1:0]  d_axi_bresp,
input         d_axi_bvalid,
output        d_axi_bready,

// 输出到WB阶段
output [31:0] mem_wb_alu_result,
output [31:0] mem_wb_mem_data,
output [4:0]  mem_wb_rd_addr,
output        mem_wb_reg_write,
output [1:0]  mem_wb_reg_src,
output        mem_wb_valid,

// 异常输出
output        load_addr_misaligned,
output        store_addr_misaligned
```

### 4.4.3 地址对齐检测

```verilog
wire [1:0] addr_low = ex_mem_alu_result[1:0];

// Load地址对齐检查
assign load_addr_misaligned = ex_mem_mem_read && ex_mem_valid && (
  (ex_mem_mem_size == 3'b001 && addr_low[0] != 1'b0) ||  // Half-word
  (ex_mem_mem_size == 3'b010 && addr_low != 2'b00)       // Word
);

// Store地址对齐检查
assign store_addr_misaligned = ex_mem_mem_write && ex_mem_valid && (
  (ex_mem_mem_size == 3'b001 && addr_low[0] != 1'b0) ||  // Half-word
  (ex_mem_mem_size == 3'b010 && addr_low != 2'b00)       // Word
);
```

### 4.4.4 AXI读操作

```verilog
// 读地址通道
assign d_axi_araddr  = ex_mem_alu_result;
assign d_axi_arprot  = 3'b100;                  // 特权,安全,数据
assign d_axi_arvalid = ex_mem_mem_read && !load_addr_misaligned;
assign d_axi_rready  = 1'b1;

// 读数据处理
reg [31:0] mem_rdata;
always @(*) begin
  case (ex_mem_mem_size)
    3'b000: begin  // Byte
      case (addr_low)
        2'b00: mem_rdata = ex_mem_mem_unsigned ?
                           {24'b0, d_axi_rdata[7:0]} :
                           {{24{d_axi_rdata[7]}}, d_axi_rdata[7:0]};
        2'b01: mem_rdata = ex_mem_mem_unsigned ?
                           {24'b0, d_axi_rdata[15:8]} :
                           {{24{d_axi_rdata[15]}}, d_axi_rdata[15:8]};
        2'b10: mem_rdata = ex_mem_mem_unsigned ?
                           {24'b0, d_axi_rdata[23:16]} :
                           {{24{d_axi_rdata[23]}}, d_axi_rdata[23:16]};
        2'b11: mem_rdata = ex_mem_mem_unsigned ?
                           {24'b0, d_axi_rdata[31:24]} :
                           {{24{d_axi_rdata[31]}}, d_axi_rdata[31:24]};
      endcase
    end
    3'b001: begin  // Half-word
      if (addr_low[1]) begin
        mem_rdata = ex_mem_mem_unsigned ?
                    {16'b0, d_axi_rdata[31:16]} :
                    {{16{d_axi_rdata[31]}}, d_axi_rdata[31:16]};
      end else begin
        mem_rdata = ex_mem_mem_unsigned ?
                    {16'b0, d_axi_rdata[15:0]} :
                    {{16{d_axi_rdata[15]}}, d_axi_rdata[15:0]};
      end
    end
    3'b010: begin  // Word
      mem_rdata = d_axi_rdata;
    end
    default: begin
      mem_rdata = 32'b0;
    end
  endcase
end
```

### 4.4.5 AXI写操作

```verilog
// 写地址通道
assign d_axi_awaddr  = ex_mem_alu_result;
assign d_axi_awprot  = 3'b100;
assign d_axi_awvalid = ex_mem_mem_write && !store_addr_misaligned;

// 写数据通道
reg [31:0] wdata;
reg [3:0]  wstrb;

always @(*) begin
  case (ex_mem_mem_size)
    3'b000: begin  // Byte
      wdata = {4{ex_mem_rs2_data[7:0]}};
      case (addr_low)
        2'b00: wstrb = 4'b0001;
        2'b01: wstrb = 4'b0010;
        2'b10: wstrb = 4'b0100;
        2'b11: wstrb = 4'b1000;
      endcase
    end
    3'b001: begin  // Half-word
      wdata = {2{ex_mem_rs2_data[15:0]}};
      wstrb = addr_low[1] ? 4'b1100 : 4'b0011;
    end
    3'b010: begin  // Word
      wdata = ex_mem_rs2_data;
      wstrb = 4'b1111;
    end
    default: begin
      wdata = 32'b0;
      wstrb = 4'b0000;
    end
  endcase
end

assign d_axi_wdata  = wdata;
assign d_axi_wstrb  = wstrb;
assign d_axi_wvalid = ex_mem_mem_write && !store_addr_misaligned;
assign d_axi_bready = 1'b1;
```

### 4.4.6 MEM/WB流水线寄存器

```verilog
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    mem_wb_alu_result <= 32'h0;
    mem_wb_mem_data   <= 32'h0;
    mem_wb_rd_addr    <= 5'h0;
    mem_wb_reg_write  <= 1'b0;
    mem_wb_reg_src    <= 2'b0;
    mem_wb_valid      <= 1'b0;
  end else begin
    mem_wb_alu_result <= ex_mem_alu_result;
    mem_wb_mem_data   <= (d_axi_rvalid && d_axi_rresp == 2'b00) ?
                         mem_rdata : 32'h0;
    mem_wb_rd_addr    <= ex_mem_rd_addr;
    mem_wb_reg_write  <= ex_mem_reg_write;
    mem_wb_reg_src    <= ex_mem_reg_src;
    mem_wb_valid      <= ex_mem_valid;
  end
end
```

---

## 4.5 WB (Write Back) 写回阶段

### 4.5.1 功能描述

WB阶段负责将结果写回寄存器堆，主要功能包括：
- 选择正确的写回数据源
- 将数据写回目标寄存器
- 为数据前递提供数据

### 4.5.2 主要信号

```verilog
// 从MEM阶段输入
input  [31:0] mem_wb_alu_result,
input  [31:0] mem_wb_mem_data,
input  [31:0] mem_wb_pc_plus_4,
input  [4:0]  mem_wb_rd_addr,
input         mem_wb_reg_write,
input  [1:0]  mem_wb_reg_src,
input         mem_wb_valid,

// 寄存器堆写接口
output [4:0]  rd_addr,
output [31:0] rd_data,
output        reg_write
```

### 4.5.3 写回数据选择

```verilog
reg [31:0] wb_data;

always @(*) begin
  case (mem_wb_reg_src)
    2'b00: wb_data = mem_wb_alu_result;  // ALU结果
    2'b01: wb_data = mem_wb_mem_data;    // 存储器数据
    2'b10: wb_data = mem_wb_pc_plus_4;   // PC+4 (JAL/JALR)
    default: wb_data = 32'b0;
  endcase
end

assign rd_addr = mem_wb_rd_addr;
assign rd_data = wb_data;
assign reg_write = mem_wb_reg_write && mem_wb_valid && (mem_wb_rd_addr != 5'b0);
```

### 4.5.4 寄存器堆

```verilog
module register_file (
  input         clk,
  input         rst_n,

  // 读端口1
  input  [4:0]  rs1_addr,
  output [31:0] rs1_data,

  // 读端口2
  input  [4:0]  rs2_addr,
  output [31:0] rs2_data,

  // 写端口 (来自WB阶段)
  input  [4:0]  rd_addr,
  input  [31:0] rd_data,
  input         reg_write,

  // 内部前递：来自ID/EX阶段 (最高优先级)
  input  [4:0]  id_ex_rd_addr,
  input  [31:0] id_ex_rd_data,
  input         id_ex_reg_write,

  // 内部前递：来自EX/MEM阶段 (非Load指令)
  input  [4:0]  ex_mem_rd_addr,
  input  [31:0] ex_mem_rd_data,
  input         ex_mem_reg_write
);

  // 32个寄存器 (x1-x31)
  reg [31:0] regs [1:31];  // x0不存储

  // 写操作 (同步)
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // 复位
    end else if (reg_write && rd_addr != 5'b0) begin
      regs[rd_addr] <= rd_data;
    end
  end

  // 读操作 (组合逻辑，含多级前递)
  // 优先级: ID/EX > WB写入 > EX/MEM > 寄存器数组
  assign rs1_data = (rs1_addr == 5'h0) ? 32'h0 :
                    (id_ex_reg_write  && rs1_addr == id_ex_rd_addr  && id_ex_rd_addr  != 5'h0) ? id_ex_rd_data  :
                    (reg_write        && rs1_addr == rd_addr)                                   ? rd_data        :
                    (ex_mem_reg_write && rs1_addr == ex_mem_rd_addr && ex_mem_rd_addr != 5'h0) ? ex_mem_rd_data :
                    regs[rs1_addr];

  assign rs2_data = (rs2_addr == 5'h0) ? 32'h0 :
                    (id_ex_reg_write  && rs2_addr == id_ex_rd_addr  && id_ex_rd_addr  != 5'h0) ? id_ex_rd_data  :
                    (reg_write        && rs2_addr == rd_addr)                                   ? rd_data        :
                    (ex_mem_reg_write && rs2_addr == ex_mem_rd_addr && ex_mem_rd_addr != 5'h0) ? ex_mem_rd_data :
                    regs[rs2_addr];

endmodule
```

---

[← 上一章: 顶层架构](./03_top_architecture.md) | [下一章: 指令集支持 →](./05_instruction_set.md)
