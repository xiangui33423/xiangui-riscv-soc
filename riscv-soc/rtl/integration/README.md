# CPU-GPU 异构 NoC 系统

## 系统架构

4x4 Mesh NoC，节点布局：

```
     X=0      X=1      X=2      X=3
Y=0  CPU-0    CPU-1    CPU-2    CPU-3
Y=1  GPU-0    GPU-1    ---      ---
Y=2  MEM-0    ---      ---      ---
Y=3  ---      ---      ---      ---
```

## 硬件模块

### NoC适配器
- `cpu_noc_node.sv` - CPU AXI → NoC
- `gpu_noc_node.sv` - GPU控制 → NoC
- `mem_noc_node.sv` - NoC → 共享内存

### GPU核心
- `gpu_top.sv` - 16核并行处理器
- `gpu_core.sv` - 单个处理核心
- `gpu_cache.sv` - 2KB cache
- `gpu_shared_mem.sv` - 4KB共享内存
- `gpu_barrier.sv` - 同步单元

### 集成
- `hetero_noc_top.sv` - 系统顶层
- `tb_hetero_noc.sv` - 测试bench

## 软件驱动

### API
```c
#include "gpu_driver.h"

// 初始化
gpu_init(GPU0_NODE_ADDR);

// 加载程序
uint32_t prog[] = {...};
gpu_load_program(GPU0_NODE_ADDR, prog, size);

// 启动并等待
gpu_launch_sync(GPU0_NODE_ADDR);
```

### 示例
- `software/gpu_example.c` - 向量加法、矩阵乘法

## 使用流程

1. CPU通过NoC发送GPU命令
2. GPU加载程序到指令内存
3. GPU启动16个核心并行执行
4. 核心通过共享内存/cache访问数据
5. 完成后返回状态给CPU

## 编译测试

```bash
# 仿真测试
verilator --cc sim/tb_hetero_noc.sv --exe --build
./obj_dir/Vtb_hetero_noc
```
