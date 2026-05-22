# CI/CD Configuration Guide

This document describes the Continuous Integration/Continuous Deployment (CI/CD) pipeline for the RISC-V 32I CPU project.

## Pipeline Overview

The CI/CD pipeline is defined in `.gitlab-ci.yml` and consists of the following stages:

```
1. lint        → Code quality checks
2. sim_test    → RTL simulation tests
3. src_chk     → Source verification
4. run_syn     → Synthesis
5. bit_gen     → Bitstream generation
6. reuse       → Artifact reuse
7. fpga_run    → FPGA evaluation
8. wav_gen     → Waveform generation
9. report      → Report generation
```

## Stage Details

### 1. Lint Stage

Performs code quality checks without running simulations.

**Jobs:**
- `sv_lint`: SystemVerilog linting using Verilator
- `style_check`: Coding style compliance check
- `todo_check`: Counts TODO/FIXME items (warns if > 50)

**Triggers:**
- Merge requests
- Commits to `main` or `dev-*` branches

**Example:**
```bash
# Run locally
verilator --lint-only -Wall rtl/core/*.sv
python3 build_scripts/check_style.py rtl/core/
```

### 2. Simulation Test Stage

Runs RTL verification tests for individual modules.

**Jobs:**
- `test_register_file`: Tests register file module
- `test_if_stage`: Tests instruction fetch stage
- `test_id_stage`: Tests instruction decode stage
- `test_all_modules`: Runs all module tests
- `test_cpu_integration`: Full CPU integration test (if available)

**Triggers:**
- When `TARGET_DESIGN` is `custom_cpu` or `simple_cpu`
- Merge requests
- File changes in corresponding RTL or testbench files

**Artifacts:**
- Waveform files (`.vcd`)
- Log files
- Expires in 1 week

**Example:**
```bash
# Run locally
cd sim
make test_regfile SIM=verilator
make all SIM=verilator
```

### 3. Source Check Stage

Original FPGA flow checks + software compilation.

**Jobs:**
- `rtl_chk`: RTL syntax check for basic designs
- `custom_cpu_chk`: RTL check for custom CPU
- `software`: Compile workloads
- `emu_transform`: Transform for emulation

### 4-8. FPGA Flow Stages

These stages handle FPGA synthesis, implementation, and testing:
- Synthesis optimization
- Bitstream generation (parallel for multiple roles)
- FPGA evaluation on hardware
- Performance benchmarking

### 9. Report Stage

Generates summary reports.

**Jobs:**
- `synthesis_report`: HTML/JSON synthesis summary
- `test_coverage_report`: HTML/JSON test coverage report
- `pipeline_success`: Success notification

**Artifacts:**
- `reports/synthesis_summary.html`
- `reports/coverage.html`
- JSON data files
- Expires in 1 month

## Environment Variables

Configure the pipeline using these variables (defined in `lab_env.yml` and `emu_settings.yml`):

```yaml
# Main configuration
TARGET_DESIGN: "custom_cpu"    # example, alu, simple_cpu, custom_cpu, custom_cpu_emu
CPU_ISA: "riscv32"             # riscv32 or mips
SIM_DUT_TYPE: "turbo"          # single_cycle, multi_cycle, turbo

# Simulation
SIM_TOOL: "verilator"          # verilator or iverilog
COVERAGE_THRESHOLD: "80"       # Minimum coverage percentage

# Emulation
EMU_BENCH_SUITE: "microbench"
EMU_BENCH_NAME: "15pz"
EMU_REPLAY_WINDOW: 10000
```

## Workflow Rules

### Skip CI for Documentation

Commits starting with `docs`, `Docs`, or `DOCS` skip the pipeline:

```bash
git commit -m "docs: Update README"  # ← Skips CI
```

### Skip CI for WIP

Work-in-progress commits skip the pipeline:

```bash
git commit -m "WIP: Implementing new feature"  # ← Skips CI
```

### Trigger on Specific File Changes

Tests run automatically when related files change:

```yaml
changes:
  - rtl/core/register_file.sv
  - testbench/tb_register_file.sv
```

## Running Jobs Locally

### Lint Checks

```bash
# SystemVerilog lint
for file in rtl/core/*.sv; do
  verilator --lint-only -Wall -Wno-fatal "$file"
done

# Style check
python3 build_scripts/check_style.py rtl/core/

# TODO count
grep -rn "TODO\|FIXME" rtl/ testbench/ --include="*.sv"
```

### Simulation Tests

```bash
cd sim

# Run individual tests
make test_regfile SIM=verilator
make test_if SIM=verilator
make test_id SIM=verilator

# Run all tests
make all SIM=verilator

# Use iverilog instead
make test_regfile SIM=iverilog

# Clean
make clean
```

### Generate Reports

```bash
# Synthesis report (requires synthesis artifacts)
python3 build_scripts/gen_syn_report.py fpga/vivado_out/

# Coverage report (requires test logs)
python3 build_scripts/gen_coverage_report.py sim/build/
```

## Artifacts

### What Gets Saved

| Stage | Artifact | Retention |
|-------|----------|-----------|
| sim_test | `.vcd` waveforms, logs | 1 week |
| run_syn | Synthesis checkpoints, reports | 1 week |
| bit_gen | Bitstreams (`.bit.bin`), reports | 2 weeks |
| wav_gen | Simulation waveforms | 1 month |
| report | HTML/JSON reports | 1 month |

### Accessing Artifacts

In GitLab:
1. Go to **CI/CD > Pipelines**
2. Click on a pipeline
3. Click **Download** next to job artifacts

## Debugging Failed Jobs

### Lint Failures

Check the error messages:
```
❌ ERRORS (3):
  rtl/core/alu.sv:45: Tab character found, use 4 spaces
```

Fix and recommit.

### Test Failures

1. Download test artifacts
2. Open waveform in GTKWave:
   ```bash
   gtkwave sim/build/tb_register_file.vcd
   ```
3. Check log files for assertion failures
4. Fix RTL or testbench

### Synthesis Failures

1. Check synthesis reports in artifacts
2. Look for timing violations, resource over-utilization
3. Review Vivado error messages

## Docker Images

The pipeline uses these Docker images:

- `verilator/verilator:latest` - For linting and simulation
- `python:3.9-slim` - For report generation
- `alpine:latest` - For lightweight tasks
- Project-specific images - For FPGA synthesis

## Best Practices

### 1. Commit Messages

Use conventional commit format:
```
feat: Add new ALU operation
fix: Correct register file write logic
test: Add testbench for hazard detection
docs: Update architecture documentation
```

### 2. Branch Strategy

- `main` - Stable, tested code
- `dev-*` - Development branches
- Feature branches - For new features

### 3. Before Pushing

Run local checks:
```bash
# Lint
verilator --lint-only -Wall rtl/core/*.sv

# Test
cd sim && make all

# Style
python3 build_scripts/check_style.py rtl/core/
```

### 4. Merge Requests

All changes to `main` should go through MR with:
- Passing CI pipeline
- Code review
- Updated documentation

## Troubleshooting

### Job Stuck/Timeout

- Check runner availability
- Increase timeout if needed (max 2 retries configured)

### Missing Artifacts

- Artifacts expire after retention period
- Download immediately after pipeline completion

### Permission Issues

- Ensure scripts have execute permissions:
  ```bash
  chmod +x build_scripts/*.py
  chmod +x build_scripts/*.sh
  ```

## Support Scripts

### check_style.py

Validates SystemVerilog code style:
- Indentation (4 spaces, no tabs)
- Naming conventions
- File headers
- Line length

### gen_syn_report.py

Parses Vivado synthesis reports:
- Resource utilization (LUTs, FFs, DSPs, BRAMs)
- Timing (WNS, WHS)
- Generates HTML + JSON reports

### gen_coverage_report.py

Analyzes test results:
- Pass/fail counts
- Coverage percentage
- Generates HTML + JSON reports

## Future Enhancements

Planned improvements:

- [ ] Code coverage metrics (line/branch/toggle)
- [ ] Automated regression testing
- [ ] Performance tracking over time
- [ ] Slack/Email notifications
- [ ] Nightly builds
- [ ] Release automation
- [ ] Documentation deployment

## References

- [GitLab CI/CD Documentation](https://docs.gitlab.com/ee/ci/)
- [Verilator Manual](https://verilator.org/guide/latest/)

---

**Last Updated:** 2026-02-15
**Maintainer:** Auto-generated
