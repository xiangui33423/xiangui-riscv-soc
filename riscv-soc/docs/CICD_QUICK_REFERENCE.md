# CI/CD 快速参考卡

## 🚀 常用命令

### 本地测试
```bash
# Lint 检查
verilator --lint-only -Wall rtl/core/*.sv

# 代码风格检查
python3 build_scripts/check_style.py rtl/core/

# 运行测试
cd sim && make all SIM=verilator

# 单个测试
cd sim && make test_regfile SIM=verilator
```

### Git 提交
```bash
# 功能开发
git commit -m "feat: Add new feature"

# Bug 修复
git commit -m "fix: Correct register write"

# 测试更新
git commit -m "test: Add testbench for ALU"

# 文档更新（跳过 CI）
git commit -m "docs: Update README"

# WIP（跳过 CI）
git commit -m "WIP: Work in progress"
```

## 📊 Pipeline 阶段

| 阶段 | 用途 | 时长 |
|------|------|------|
| lint | 代码检查 | ~2 min |
| sim_test | 仿真测试 | ~5-10 min |
| src_chk | 源码验证 | ~3 min |
| run_syn | 综合 | ~20-30 min |
| bit_gen | 比特流生成 | ~40-60 min |
| fpga_run | FPGA 评估 | 变化 |
| report | 报告生成 | ~2 min |

## 🔍 查看报告

### 在 GitLab
1. **CI/CD** → **Pipelines**
2. 点击最新 pipeline
3. **Download artifacts**
4. 打开 `reports/` 目录

### 报告类型
- `synthesis_summary.html` - 综合报告
- `coverage.html` - 测试覆盖率
- `*.vcd` - 波形文件（用 GTKWave 打开）

## 📝 环境变量

在 `lab_env.yml` 配置：

```yaml
TARGET_DESIGN: "custom_cpu"  # 目标设计
CPU_ISA: "riscv32"           # 指令集
SIM_DUT_TYPE: "turbo"        # DUT 类型
```

## 🐛 故障排查

### Lint 失败
```bash
# 查看具体错误
verilator --lint-only -Wall rtl/core/<file>.sv
```

### 测试失败
```bash
# 本地运行
cd sim && make test_id SIM=verilator

# 查看波形
gtkwave sim/build/tb_id_stage.vcd
```

### Pipeline 卡住
- 检查 Runner 状态
- 查看 job 日志
- 必要时重新运行

## 📦 制品保留

| 类型 | 保留期 |
|------|--------|
| 测试波形和日志 | 1 周 |
| 综合检查点 | 1 周 |
| 比特流 | 2 周 |
| 报告 | 1 个月 |

## 🎯 最佳实践

✅ **DO**
- 提交前本地测试
- 使用语义化提交消息
- 及时修复失败的测试
- 定期查看报告

❌ **DON'T**
- 提交未测试的代码
- 忽略 lint 警告
- 直接 push 到 main
- 积累太多 TODO

## 📚 文档链接

- 详细指南: `docs/CICD_GUIDE.md`
- 配置总结: `docs/CICD_SUMMARY.md`

## 💡 提示

- **跳过 CI**: 提交消息以 `docs:` 或 `WIP:` 开头
- **快速测试**: 修改单个文件时只运行相关测试
- **并行测试**: Merge Request 会并行运行多个测试
- **报告下载**: Pipeline 完成后立即下载，会过期！

---
**更新时间**: 2026-02-15
