# RISC-V GPGPU Implementation

## 概述

这是一个挂载到NoC上的RISC-V GPGPU实现，支持16个并行处理核心。

## 架构特性

- **16个并行处理核心**（可配置到32个）
- **共享内存**：4KB片上快速内存，支持线程间通信
- **Barrier同步**：支持线程同步原语
- **NoC接口**：通过NoC与CPU通信
- **SIMD执行模型**：所有核心执行相同指令

## 指令集

### 算术运算
- `GPU_ADD` - 加法
- `GPU_SUB` - 减法
- `GPU_MUL` - 乘法
- `GPU_SLT/SLTU` - 比较

### 逻辑运算
- `GPU_AND/OR/XOR` - 位运算
- `GPU_SLL/SRL/SRA` - 移位

### 内存访问
- `GPU_LOADSH/STORESH` - 共享内存读写
- `GPU_LOADGL/STOREGL` - 全局内存读写

### 同步
- `GPU_BARRIER` - 线程同步
- `GPU_HALT` - 停止执行

## 使用方式

1. **加载程序**：通过NoC发送`CMD_LOAD_PROG`命令
2. **启动执行**：发送`CMD_LAUNCH`命令
3. **等待完成**：GPU并行执行所有核心
4. **读取结果**：通过NoC读取状态和结果

## 文件结构

```
rtl/gpu/
├── gpu_pkg.sv          - 包定义
├── gpu_core.sv         - 处理核心
├── gpu_regfile.sv      - 寄存器文件
├── gpu_shared_mem.sv   - 共享内存
├── gpu_barrier.sv      - 同步单元
├── gpu_noc_adapter.sv  - NoC适配器
└── gpu_top.sv          - 顶层模块
```

## 扩展方向

- 添加全局内存控制器
- 实现更复杂的调度器
- 支持多warp调度
- 添加纹理单元
