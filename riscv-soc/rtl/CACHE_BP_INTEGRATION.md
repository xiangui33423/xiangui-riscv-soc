# RV64 Superscalar CPU - Cache 和分支预测集成

## 新增模块

### 1. Gshare 分支预测器 (`gshare_predictor.sv`)
- **功能**: 使用全局历史寄存器 (GHR) 和模式历史表 (PHT) 进行分支预测
- **参数**:
  - `GHR_WIDTH = 8`: 全局历史位宽
  - `PHT_SIZE = 256`: 模式历史表大小
- **特性**:
  - 2-bit 饱和计数器
  - PC 与 GHR 异或索引
  - 动态更新预测状态

### 2. BTB 分支目标缓冲 (`btb.sv`)
- **功能**: 缓存分支指令的目标地址
- **参数**: `ENTRIES = 256`
- **特性**:
  - Tag + Valid + Target 存储
  - 快速目标地址查找
  - 支持预测更新

### 3. I-Cache (`icache_simple.sv`)
- **功能**: 指令缓存
- **参数**:
  - `CACHE_SIZE = 4096`: 4KB 缓存
  - `LINE_SIZE = 32`: 32 字节缓存行
- **特性**:
  - 直接映射
  - Read-only
  - 自动 refill

### 4. D-Cache (`dcache_simple.sv`)
- **功能**: 数据缓存
- **参数**:
  - `CACHE_SIZE = 4096`: 4KB 缓存
  - `LINE_SIZE = 32`: 32 字节缓存行
- **特性**:
  - 直接映射
  - Write-through 策略
  - 读写分离

## 集成架构

### rv64_superscalar_6stage_cached.sv

新的顶层模块集成了：
1. **Gshare 预测器** - 预测分支方向
2. **BTB** - 提供分支目标地址
3. **I-Cache** - 缓存指令访问
4. **D-Cache** - 缓存数据访问

### 工作流程

#### IF 阶段增强
```
PC → Gshare + BTB → 预测taken?
  ├─ Yes: PC = BTB_target
  └─ No:  PC = PC + 8
```

#### 分支预测更新
```
EX 阶段解析分支 → 更新 Gshare PHT + GHR
                 → 更新 BTB (taken时)
```

#### Cache 集成
```
CPU ←→ I-Cache ←→ Memory (指令)
CPU ←→ D-Cache ←→ Memory (数据)
```

## 性能提升

1. **分支预测**: 减少分支延迟，提高流水线效率
2. **Cache**: 降低内存访问延迟
3. **双发射**: 保持原有超标量特性

## 使用说明

编译时包含所有新模块：
```bash
iverilog -g2012 \
  rtl/core/gshare_predictor.sv \
  rtl/core/btb.sv \
  rtl/cache/icache_simple.sv \
  rtl/cache/dcache_simple.sv \
  rtl/core/rv64_superscalar_6stage_cached.sv \
  sim/tb_rv64_cached.sv
```

## 注意事项

- 当前实现为简化版本，完整流水线逻辑需要从原 `rv64_superscalar_6stage.sv` 集成
- Cache 采用直接映射，可扩展为组相联
- 分支预测器参数可调整以优化性能
