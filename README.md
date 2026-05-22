# Xiangui RISC-V SoC

这是一个面向 RISC-V SoC 原型验证的硬件/软件协同工程。仓库主体在 `riscv-soc/`，包含 RV64 CPU、缓存层次、NoC、异构 GPU 节点、FPGA 工程脚本、Verilator/SystemVerilog 仿真环境，以及用于裸机和 Linux 启动验证的软件镜像构建脚本。

## 项目概览

- RV64 双发射超标量 CPU：核心实现位于 `riscv-soc/rtl/core/`，包含 6 级流水线、译码、发射、CSR、TLB/MMU、LSU、UART、Timer 等模块。
- 缓存与内存系统：`riscv-soc/rtl/cache/` 和 `riscv-soc/rtl/mem/` 提供 I/D Cache、L2/L3 Cache、共享内存和 AXI/DRAM 相关模块。
- NoC 与多核集成：`riscv-soc/rtl/noc/`、`riscv-soc/rtl/integration/` 包含 Mesh NoC、Mailbox、CPU/NoC 节点和多核平台集成。
- 异构 GPU 原型：`riscv-soc/rtl/gpu/` 提供挂接到 NoC 的简化 GPGPU 模块和驱动示例。
- 软件与工作负载：`riscv-soc/software/` 和 `riscv-soc/software/workload/` 包含裸机测试、OpenSBI/Linux 启动镜像生成、CoreMark/Dhrystone 等 workload。
- FPGA/加速器：`riscv-soc/fpga/` 和 `riscv-soc/acc/` 包含 Vivado/HLS 脚本、UCAS-COD 相关工程和矩阵乘加速器示例。
- Linux 启动验证：提供单核、SMP、4-core 和 16-core Linux 启动回归脚本，可在 Verilator 仿真中检查启动到用户态或多核 bring-up。

## 系统架构

下面是当前工程的大致结构。不同 testbench 会按验证目标裁剪部分模块，但主线是 RV64 CPU 集群通过缓存层次、NoC 和 MMIO 子系统访问内存、外设和异构节点。

```mermaid
flowchart TB
    subgraph Host["Host / Verification"]
        Workload["Bare-metal tests\nOpenSBI-like firmware\nLinux boot images"]
        Verilator["Verilator / SV testbenches\nsim/ + testbench/"]
    end

    subgraph SoC["RISC-V SoC Prototype"]
        subgraph CPUCluster["CPU Cluster"]
            Core0["RV64 Core 0\n6-stage dual-issue"]
            CoreN["RV64 Core N\nSMP configurations"]
            ICache["I-Cache / prefetch"]
            DCache["D-Cache"]
        end

        L2["Private/shared L2 Cache"]
        L3["Shared L3 / scratchpad memory"]
        NoC["Mesh NoC\nmailbox + packet routing"]
        MMIO["MMIO subsystem\nUART / timer / PLIC / host status"]
        Security["Security island\nACL / programmable checks"]
        GPU["NoC-attached GPGPU prototype"]
        DRAM["AXI memory / DRAM model"]
    end

    Workload --> Verilator
    Verilator --> SoC
    Core0 --> ICache
    CoreN --> ICache
    Core0 --> DCache
    CoreN --> DCache
    ICache --> L2
    DCache --> L2
    L2 --> L3
    L3 --> DRAM
    L2 <--> NoC
    NoC <--> MMIO
    NoC <--> Security
    NoC <--> GPU
    NoC <--> DRAM
```

## 目录结构

```text
.
├── README.md
├── .gitignore
├── noc_mesh/                 # 独立 NoC mesh 草稿/实验目录
└── riscv-soc/
    ├── rtl/                  # SystemVerilog RTL
    │   ├── core/             # RV32/RV64 CPU、CSR、MMU、外设
    │   ├── cache/            # I/D/L2/L3 cache
    │   ├── noc/              # Mesh NoC 与安全子系统
    │   ├── gpu/              # NoC-attached GPGPU 原型
    │   ├── integration/      # SoC/CPU/NoC 集成顶层
    │   └── mem/              # AXI/DRAM 控制相关模块
    ├── sim/                  # 仿真 testbench 和 Verilator/C++ harness
    ├── testbench/            # 单元级 testbench 与内存模型
    ├── software/             # 裸机程序、Linux/OpenSBI 启动镜像脚本
    ├── fpga/                 # FPGA 工程与 Vivado flow
    ├── acc/                  # HLS/PCIe/CDMA 加速器示例
    ├── build_scripts/        # Makefile include 与构建辅助脚本
    └── docs/                 # 架构、流水线、缓存、测试覆盖文档
```

## 环境依赖

基础验证通常需要：

- Verilator
- Icarus Verilog，可选，用于部分简单仿真
- GNU Make、Bash、Python 3
- RISC-V 交叉工具链，例如 `riscv64-unknown-elf-gcc`
- Device Tree Compiler，可选，用于 Linux/DTB 构建
- Vivado/Vitis/Vivado HLS，可选，用于 FPGA 和 HLS 相关 flow

macOS 上可参考：

```bash
brew install verilator icarus-verilog dtc
brew tap riscv/riscv
brew install riscv-tools
```

不同机器上的 RISC-V 工具链前缀可能不同；如需指定，请通过环境变量或修改 `riscv-soc/build_scripts/compiler.mk` 中的配置。

## 快速开始

进入主工程目录：

```bash
cd riscv-soc
```

运行基础 lint 验证：

```bash
./verify.sh
```

运行更完整的平台回归：

```bash
./verify.sh --full
```

单独运行 L2/NoC 平台回归：

```bash
./test_l2_platform_regression.sh
```

运行 Linux SMP 启动仿真示例：

```bash
./test_l2_linux_4core_boot.sh auto
```

常用模式：

```bash
./test_l2_linux_4core_boot.sh build-linux
./test_l2_linux_4core_boot.sh build-sim
./test_l2_linux_4core_boot.sh run
```

## Linux 启动验证

本工程包含 Linux 启动镜像生成和 Verilator 启动回归脚本。脚本的 `auto` 模式会复用已有镜像和仿真模型；如果缺少必要产物，会自动构建缺失部分。

```bash
cd riscv-soc

# 单核 Linux 启动，覆盖 init userspace、security demo、GPU demo 等路径
./test_l2_linux_boot.sh auto

# 通用 SMP Linux 启动，覆盖多核 bring-up、用户态 pingpong、security/GPU demo
./test_l2_linux_smp_boot.sh auto

# 4-core SMP Linux 启动回归
./test_l2_linux_4core_boot.sh auto

# 16-core SMP Linux 启动回归
./test_l2_linux_16core_boot.sh auto
```

常用模式：

```bash
./test_l2_linux_boot.sh build-linux
./test_l2_linux_boot.sh build-sim
./test_l2_linux_boot.sh run
./test_l2_linux_boot.sh all
```

相关脚本和产物：

- Linux 镜像构建：`riscv-soc/software/build_linux_boot.sh`
- Linux SMP 镜像构建：`riscv-soc/software/build_linux_smp_boot.sh`
- 启动镜像和 firmware：`riscv-soc/software/linux*_boot_image.*`、`riscv-soc/software/linux*_handoff_fw.*`
- 仿真日志：`riscv-soc/out/linux*_boot/`
- Linux 源码/构建目录默认位于 `riscv-soc/third_party/linux_boot/`，该目录作为外部依赖不纳入 Git。

## 软件 workload

UCAS-COD workload 位于：

```text
riscv-soc/software/workload/ucas-cod/
```

示例：

```bash
cd riscv-soc/software/workload/ucas-cod/benchmark/simple_test/hello
make
```

CoreMark 和 Dhrystone 位于：

```text
riscv-soc/software/workload/ucas-cod/benchmark/perf_test/
```

## 仿真与输出

仿真和构建过程中会生成大量中间文件，常见位置包括：

- `riscv-soc/obj_dir*/`
- `riscv-soc/sim/obj_dir*/`
- `riscv-soc/out/`
- `riscv-soc/software/*.elf`
- `riscv-soc/software/*.bin`
- `riscv-soc/software/*.hex`
- `riscv-soc/fpga/vivado_*`

这些文件已由根目录 `.gitignore` 过滤。若需要清理本地生成物，可以先确认工作区状态，再按目标目录手动删除。

## 更多文档

- `riscv-soc/docs/01_overview.md`
- `riscv-soc/docs/03_top_architecture.md`
- `riscv-soc/docs/04_pipeline_design.md`
- `riscv-soc/docs/08_cache_design.md`
- `riscv-soc/rtl/noc/README.md`
- `riscv-soc/rtl/gpu/README.md`
- `riscv-soc/rtl/integration/README.md`

## 版本控制提示

根目录是当前 Git 仓库入口，`riscv-soc/` 已作为普通源码目录纳入版本控制。仿真输出、Verilator `obj_dir*`、Linux 构建目录、软件二进制产物和 Vivado/HLS 临时文件已通过 `.gitignore` 过滤。
