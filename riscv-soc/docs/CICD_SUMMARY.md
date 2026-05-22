# CI/CD 配置完成总结

## 完成时间
2026-02-15

## 改进概览

我已经为您的 RISC-V 32I CPU 项目完成了全面的 CI/CD 配置升级。以下是所有改进的详细说明。

---

## 📋 新增功能

### 1. 新增 CI/CD 阶段

原有的 CI/CD 配置主要针对 FPGA 综合和部署，现在新增了以下阶段：

#### **Lint Stage（代码检查阶段）**
- ✅ SystemVerilog 代码 lint 检查（使用 Verilator）
- ✅ 代码风格合规性检查
- ✅ TODO/FIXME 项目计数检查

#### **Simulation Test Stage（仿真测试阶段）**
- ✅ 寄存器堆测试（test_register_file）
- ✅ 取指阶段测试（test_if_stage）
- ✅ 译码阶段测试（test_id_stage）
- ✅ 所有模块测试（test_all_modules）
- ✅ CPU 集成测试（test_cpu_integration）

#### **Report Stage（报告生成阶段）**
- ✅ 综合报告自动生成（HTML + JSON）
- ✅ 测试覆盖率报告（HTML + JSON）
- ✅ Pipeline 成功通知

### 2. 智能触发规则

#### **跳过 CI 的情况**
```bash
# 文档更新跳过 CI
git commit -m "docs: Update README"

# WIP 提交跳过 CI
git commit -m "WIP: Work in progress"
```

#### **自动触发测试**
- Merge Request 时自动运行 lint 和测试
- 文件变更时只运行相关测试
- main 分支提交运行完整测试套件

### 3. 制品管理

所有阶段产出的制品都有明确的保留期限：

| 制品类型 | 保留时间 | 说明 |
|---------|---------|------|
| 测试日志和波形 | 1 周 | 用于快速调试 |
| 综合检查点 | 1 周 | 节省存储空间 |
| 比特流文件 | 2 周 | 用于 FPGA 部署 |
| 测试报告 | 1 个月 | 用于长期追踪 |
| 波形文件 | 1 个月 | 用于深度分析 |

---

## 📁 新增文件

### 1. CI/CD 配置文件

**`.gitlab-ci.yml`** (已更新)
- 完整的 9 阶段 pipeline
- 62 个 CI jobs（包括并行任务）
- 智能依赖管理
- 失败重试机制

### 2. 辅助脚本

#### **`build_scripts/check_style.py`**
检查 SystemVerilog 代码风格：
```python
# 使用方法
python3 build_scripts/check_style.py rtl/core/

# 检查项目：
# - Tab vs 空格
# - 命名规范
# - 文件头注释
# - 行长度限制
```

#### **`build_scripts/gen_syn_report.py`**
生成综合报告：
```python
# 使用方法
python3 build_scripts/gen_syn_report.py fpga/vivado_out/

# 产出：
# - reports/synthesis_summary.html
# - reports/synthesis_summary.json
```

#### **`build_scripts/gen_coverage_report.py`**
生成测试覆盖率报告：
```python
# 使用方法
python3 build_scripts/gen_coverage_report.py sim/build/

# 产出：
# - reports/coverage.html
# - reports/coverage.json
```

### 3. 文档

#### **`docs/CICD_GUIDE.md`**
详细的 CI/CD 使用指南：
- Pipeline 概述
- 每个阶段详细说明
- 本地运行方法
- 故障排查指南
- 最佳实践

---

## 🎯 Pipeline 流程图

```
┌─────────────────────────────────────────────────────────────┐
│                         TRIGGER                             │
│  (Push, MR, Scheduled)                                      │
└────────────────────┬────────────────────────────────────────┘
                     │
        ┌────────────┴────────────┐
        │   1. LINT STAGE         │
        │   - sv_lint             │
        │   - style_check         │
        │   - todo_check          │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   2. SIM_TEST STAGE     │
        │   - test_register_file  │
        │   - test_if_stage       │
        │   - test_id_stage       │
        │   - test_all_modules    │
        │   - test_cpu_integration│
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   3. SRC_CHK STAGE      │
        │   - rtl_chk             │
        │   - custom_cpu_chk      │
        │   - software            │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   4. RUN_SYN STAGE      │
        │   - run_syn             │
        │   - custom_run_syn      │
        │   - emu_run_syn         │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   5. BIT_GEN STAGE      │
        │   - bit_gen (5 parallel)│
        │   - custom_bit_gen      │
        │   - emu_bit_gen         │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   6. REUSE STAGE        │
        │   - reuse_hw            │
        │   - reuse_sw            │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   7. FPGA_RUN STAGE     │
        │   - fpga_eval           │
        │   - custom_eval         │
        │   - turbo_eval          │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   8. WAV_GEN STAGE      │
        │   - wav_gen             │
        └────────────┬────────────┘
                     │
        ┌────────────┴────────────┐
        │   9. REPORT STAGE       │
        │   - synthesis_report    │
        │   - test_coverage_report│
        │   - pipeline_success    │
        └─────────────────────────┘
```

---

## 🚀 使用方法

### 快速开始

1. **本地测试（提交前）**
```bash
# Lint 检查
verilator --lint-only -Wall rtl/core/*.sv

# 风格检查
python3 build_scripts/check_style.py rtl/core/

# 运行仿真
cd sim && make all SIM=verilator
```

2. **提交代码**
```bash
git add .
git commit -m "feat: Add new ALU operation"
git push
```

3. **查看 Pipeline**
- 访问 GitLab 项目页面
- 进入 **CI/CD > Pipelines**
- 点击最新的 pipeline 查看进度

### 配置环境变量

在 `lab_env.yml` 中设置：
```yaml
TARGET_DESIGN: "custom_cpu"  # 选择目标设计
CPU_ISA: "riscv32"           # 选择指令集
SIM_DUT_TYPE: "turbo"        # 选择 DUT 类型
```

### 下载报告

Pipeline 成功后：
1. 点击任意 job
2. 右侧选择 **"Download artifacts"**
3. 解压查看报告（`reports/` 目录）

---

## 📊 报告示例

### 综合报告（synthesis_summary.html）
```html
资源利用率
┌──────────┬────────┬───────────┬─────────┐
│ 资源类型 │ 使用量 │  可用量   │ 利用率  │
├──────────┼────────┼───────────┼─────────┤
│   LUT    │  2,345 │   53,200  │  4.41%  │
│    FF    │  1,890 │  106,400  │  1.78%  │
│   DSP    │    12  │     220   │  5.45%  │
│  BRAM    │   8.5  │     140   │  6.07%  │
└──────────┴────────┴───────────┴─────────┘

时序信息
  WNS: 2.345 ns  ✓
  WHS: 0.123 ns  ✓
```

### 测试覆盖率报告（coverage.html）
```html
测试总结
┌────────────┬────────┐
│ 总测试数   │   15   │
│ 通过测试   │   14   │
│ 失败测试   │   1    │
│ 通过率     │ 93.3%  │
└────────────┴────────┘

测试详情
  ✓ test_register_file
  ✓ test_if_stage
  ✗ test_id_stage  ← 需要修复
  ...
```

---

## 🎓 最佳实践

### 1. 提交消息规范
```bash
feat: 添加新功能
fix: 修复 bug
test: 添加测试
docs: 更新文档
style: 代码格式调整
refactor: 代码重构
perf: 性能优化
```

### 2. 分支策略
- `main` - 稳定分支，只接受 MR
- `dev-*` - 开发分支
- `feature/*` - 功能分支

### 3. Code Review
在合并到 main 前：
- ✅ CI 全部通过
- ✅ 至少一人 Review
- ✅ 文档已更新

### 4. 定期检查
- 每周查看 TODO 数量
- 每月检查覆盖率趋势
- 每季度更新依赖

---

## 🐛 故障排查

### Lint 失败
```bash
# 本地复现
verilator --lint-only -Wall rtl/core/problem_file.sv

# 查看详细错误
python3 build_scripts/check_style.py rtl/core/ | less
```

### 测试失败
```bash
# 本地运行失败的测试
cd sim
make test_id SIM=verilator

# 查看波形
gtkwave build/tb_id_stage.vcd
```

### 综合失败
1. 下载综合报告
2. 检查时序违例
3. 检查资源使用
4. 优化关键路径

---

## 📈 未来改进计划

- [ ] 集成代码覆盖率工具（如 Verilator coverage）
- [ ] 添加性能回归测试
- [ ] 自动化文档生成
- [ ] 集成 FPGA 性能监控
- [ ] Slack/Email 通知集成
- [ ] Nightly builds
- [ ] Release 自动化

---

## 📞 支持

如有问题，请：
1. 查阅 `docs/CICD_GUIDE.md`
2. 检查 GitLab pipeline 日志
3. 提交 Issue

---

## ✅ 验收清单

请验证以下功能：

### Lint 阶段
- [ ] sv_lint 能检测语法错误
- [ ] style_check 能检测风格问题
- [ ] todo_check 能统计 TODO 数量

### 测试阶段
- [ ] test_register_file 能正常运行
- [ ] test_if_stage 能正常运行
- [ ] test_id_stage 能正常运行
- [ ] 测试失败时能看到错误日志
- [ ] 能下载波形文件

### 报告阶段
- [ ] 能生成综合报告（如果运行了综合）
- [ ] 能生成测试覆盖率报告
- [ ] 报告可读性良好

### 整体
- [ ] Pipeline 在合理时间内完成
- [ ] 制品能正常下载
- [ ] 文档清晰易懂

---

**配置完成！** 🎉

您的 RISC-V CPU 项目现在拥有一个现代化的 CI/CD pipeline，能够自动检查代码质量、运行测试、生成报告，大大提高开发效率和代码质量。
