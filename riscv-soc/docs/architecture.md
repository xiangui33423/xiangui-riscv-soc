# RISC-V 32I M特权集五级流水线CPU架构文档

## 版本信息
- 文档版本: v1.2
- 创建日期: 2026-02-15
- 更新日期: 2026-02-19
- ISA: RISC-V RV32I Base Integer Instruction Set
- 特权级: Machine Mode (M-Mode)
- 流水线级数: 5级

---

## 目录
1. [概述](./01_overview.md)
2. [设计目标](./02_design_goals.md)
3. [顶层架构](./03_top_architecture.md)
4. [五级流水线详细设计](./04_pipeline_design.md)
5. [指令集支持](./05_instruction_set.md)
6. [流水线冒险处理](./06_hazard_handling.md)
7. [异常处理](./07_exception_handling.md)

---

本文档详细描述了RISC-V 32I处理器核心的架构设计，包括五级流水线实现、ID阶段早期跳转、多阶段数据前递、流水线冒险处理以及异常检测等关键特性。

各章节独立成文，便于阅读和维护。
