# Verilator Simulation Makefile for RISC-V 32I CPU

# Directories
RTL_DIR   = ../../rtl/core
CACHE_DIR = ../../rtl/cache
TB_DIR    = ../../testbench
BUILD_DIR = obj_dir

# Workload selection: make run WORKLOAD=hello  (default: fib)
WORKLOAD ?= fib
SIM_BENCH_BASE = /home/serve-ide/jcs/software/workload/ucas-cod/benchmark/simple_test
MEM_FILE ?= $(SIM_BENCH_BASE)/microbench/riscv32/sim/$(WORKLOAD).mem
CPU_ENABLE_ICACHE ?= 1
CPU_ENABLE_DCACHE ?= 1
CPU_CACHE_SIZE    ?= 16384
CPU_CACHE_WAYS    ?= 2
CPU_CACHE_LINE    ?= 16
CPU_DCACHE_SIZE   ?= 16384
CPU_DCACHE_WAYS   ?= 2
CPU_DCACHE_LINE   ?= 16
USE_GSHARE        ?= 0
# AXI memory 时序参数（ns），对应 DDR3-1600 CL11，100MHz 系统时钟
MEM_CLK_PERIOD_NS ?= 10
MEM_T_CL_NS       ?= 14
MEM_T_RCD_NS      ?= 14
MEM_T_RP_NS       ?= 14
MEM_T_RAS_NS      ?= 35
MEM_T_WR_NS       ?= 15
MEM_T_CTRL_NS     ?= 30

# Source files
RTL_SOURCES = \
	$(CACHE_DIR)/bram_sdp.sv \
	$(CACHE_DIR)/icache.sv \
	$(CACHE_DIR)/dcache.sv \
	$(RTL_DIR)/riscv32i_pkg.sv \
	$(RTL_DIR)/register_file.sv \
	$(RTL_DIR)/btb.sv \
	$(RTL_DIR)/basic_btb.sv \
	$(RTL_DIR)/gshare.sv \
	$(RTL_DIR)/forwarding_unit.sv \
	$(RTL_DIR)/hazard_detection_unit.sv \
	$(RTL_DIR)/if_id_regs.sv \
	$(RTL_DIR)/id_ex_regs.sv \
	$(RTL_DIR)/ex_mem_regs.sv \
	$(RTL_DIR)/mem_wb_regs.sv \
	$(RTL_DIR)/if_stage.sv \
	$(RTL_DIR)/id_stage.sv \
	$(RTL_DIR)/div_newton_raphson.sv \
	$(RTL_DIR)/ex_stage.sv \
	$(RTL_DIR)/mem_stage.sv \
	$(RTL_DIR)/wb_stage.sv \
	$(RTL_DIR)/riscv32i_cpu.sv

TB_SOURCES = \
	$(TB_DIR)/axi_memory.sv \
	$(TB_DIR)/uart_lite.sv \
	$(TB_DIR)/timer.sv \
	$(TB_DIR)/tb_riscv32i_cpu.sv

CPP_SOURCES = tb_main.cpp

# Verilator flags
VERILATOR_ROOT = /usr/local/share/verilator
VFLAGS = --cc --exe --trace
VFLAGS += -Wall -Wno-fatal
VFLAGS += --top-module tb_riscv32i_cpu
VFLAGS += -CFLAGS "-std=c++14"
VFLAGS += -GUSE_EXTERNAL_CLK=1 -GLOAD_FROM_FILE=1
VFLAGS += -GMEM_FILE=\"$(MEM_FILE)\"
VFLAGS += -GCPU_ENABLE_ICACHE=$(CPU_ENABLE_ICACHE)
VFLAGS += -GCPU_ENABLE_DCACHE=$(CPU_ENABLE_DCACHE)
VFLAGS += -GCPU_CACHE_SIZE=$(CPU_CACHE_SIZE)
VFLAGS += -GCPU_CACHE_WAYS=$(CPU_CACHE_WAYS)
VFLAGS += -GCPU_CACHE_LINE=$(CPU_CACHE_LINE)
VFLAGS += -GCPU_DCACHE_SIZE=$(CPU_DCACHE_SIZE)
VFLAGS += -GCPU_DCACHE_WAYS=$(CPU_DCACHE_WAYS)
VFLAGS += -GCPU_DCACHE_LINE=$(CPU_DCACHE_LINE)
VFLAGS += -GMEM_CLK_PERIOD_NS=$(MEM_CLK_PERIOD_NS)
VFLAGS += -GMEM_T_CL_NS=$(MEM_T_CL_NS)
VFLAGS += -GMEM_T_RCD_NS=$(MEM_T_RCD_NS)
VFLAGS += -GMEM_T_RP_NS=$(MEM_T_RP_NS)
VFLAGS += -GMEM_T_RAS_NS=$(MEM_T_RAS_NS)
VFLAGS += -GMEM_T_WR_NS=$(MEM_T_WR_NS)
VFLAGS += -GMEM_T_CTRL_NS=$(MEM_T_CTRL_NS)

ifeq ($(USE_GSHARE),1)
VFLAGS += -DUSE_GSHARE
endif

# Targets
.PHONY: all clean run compile

all: compile 

compile:
	@echo "Compiling with Verilator..."
	verilator $(VFLAGS) $(RTL_SOURCES) $(TB_SOURCES) $(CPP_SOURCES)
	@echo "Building simulation executable..."
	$(MAKE) -C $(BUILD_DIR) -f Vtb_riscv32i_cpu.mk VERILATOR_ROOT=$(VERILATOR_ROOT)
	@echo "Build complete!"

run: compile
	@echo "Running simulation (WORKLOAD=$(WORKLOAD))..."
	@chmod +x $(BUILD_DIR)/Vtb_riscv32i_cpu
	@SIM_MAX_CYCLES=$(SIM_MAX_CYCLES) $(BUILD_DIR)/Vtb_riscv32i_cpu

clean:
	rm -rf $(BUILD_DIR) dump.vcd

help:
	@echo "Available targets:"
	@echo "  make compile  - Compile the design with Verilator"
	@echo "  make run      - Compile and run simulation"
	@echo "  make clean    - Remove build files"
