# Mesh NoC Implementation

## 架构概述
- 4x4 Mesh 拓扑，共 16 个路由器节点
- XY routing 算法（无死锁）
- 2 个虚拟通道，每个深度为 4
- 128-bit flit 宽度
- 基于 credit 的流控机制

## 模块说明

### noc_pkg.sv
定义了 NoC 的所有参数、数据结构和类型

### input_buffer.sv
输入缓冲，支持虚拟通道，实现流控

### xy_router.sv
XY 路由算法实现，先 X 方向后 Y 方向

### rr_arbiter.sv
轮询仲裁器，用于输出端口竞争

### crossbar.sv
5x5 交叉开关（N/S/E/W/Local）

### router_node.sv
单个路由器节点，集成所有组件

### mesh_noc_top.sv
顶层模块，实例化 16 个路由器并连接成 Mesh

## 使用方法

仿真命令：
```bash
iverilog -g2012 -o sim_noc \
  rtl/noc/noc_pkg.sv \
  rtl/noc/input_buffer.sv \
  rtl/noc/xy_router.sv \
  rtl/noc/rr_arbiter.sv \
  rtl/noc/crossbar.sv \
  rtl/noc/router_node.sv \
  rtl/noc/mesh_noc_top.sv \
  sim/tb_mesh_noc.sv

vvp sim_noc
```

## 地址格式
- [7:4]: Y 坐标 (0-3)
- [3:0]: X 坐标 (0-3)
- 例如：节点(3,3) = 0x33

## 特性
✓ 虚拟通道支持
✓ Credit-based 流控
✓ 拥塞管理
✓ 无死锁路由
