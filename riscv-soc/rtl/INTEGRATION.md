# 超标量CPU集成指南

## 已完成的模块（15个）

### 核心模块
1. **L2 Cache**: `l2cache.sv` - 256KB 8路组相联
2. **MMU**: `mmu.sv`, `tlb.sv`, `ptw.sv` - SV32页表
3. **CSR**: `csr_unit.sv` - Machine模式寄存器
4. **中断**: `interrupt_ctrl.sv` - 简单PLIC
5. **原子**: `atomic_unit.sv` - lr/sc/amoswap
6. **定时器**: `timer.sv` - mtime/mtimecmp
7. **串口**: `uart.sv` - 简化UART
8. **超标量**: `issue_logic.sv`, `dual_alu.sv`, `dual_lsu.sv`
9. **流水线**: `dual_if_stage.sv`, `dual_id_stage.sv`
10. **寄存器**: `register_file.sv` - 4读2写

### 集成示例
- `riscv_superscalar_cpu.sv` - 顶层集成示例

## 验证状态
✅ 所有15个模块通过verilator语法检查
✅ 基础测试文件已创建
✅ 外设模块（Timer/UART）已实现

## Linux运行需求

### 已完成
- ✅ MMU (SV32)
- ✅ CSR寄存器
- ✅ 中断控制
- ✅ 定时器
- ✅ UART
- ✅ 原子指令
- ✅ L2 Cache

### 待完成
- ⏳ 完整流水线集成
- ⏳ 仿真环境搭建
- ⏳ OpenSBI固件
- ⏳ Linux内核镜像

## 下一步
需要完整集成所有模块到工作的流水线中。

