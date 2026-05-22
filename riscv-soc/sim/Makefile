# ============================================================================
# Makefile for RISC-V 32I CPU Simulation
# ============================================================================

# Simulator selection (iverilog or verilator)
SIM ?= verilator

# Directories
RTL_DIR = ../rtl/core
TB_DIR = ../testbench
BUILD_DIR = build

# Source files
RTL_SOURCES = $(RTL_DIR)/riscv32i_pkg.sv \
              $(RTL_DIR)/register_file.sv

MEM_DIR = ../rtl/mem

# Targets
.PHONY: all clean test_regfile test_if test_id test_ex test_wb test_fwd test_hazard test_cpu test_if_id_regs test_id_ex_regs test_ex_mem_regs test_mem_wb_regs test_security_subsystem run_security_subsystem clean_security_subsystem test_dram_ctrl test_mem_ctrl_top

all: test_regfile test_if test_id test_ex test_wb test_fwd test_hazard test_cpu

# Create build directory
$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

# Test register file
test_regfile: $(BUILD_DIR)
	@echo "=== Testing Register File ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_register_file \
		$(RTL_DIR)/register_file.sv \
		$(TB_DIR)/tb_register_file.sv
	cd $(BUILD_DIR) && vvp tb_register_file
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_register_file \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/register_file.sv \
		$(TB_DIR)/tb_register_file.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_register_file*.cpp | grep -v __ALL) > Vtb_register_file__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_register_file.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_register_file Vtb_register_file__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_register_file
endif

# Test IF stage
test_if: $(BUILD_DIR)
	@echo "=== Testing IF Stage ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_if_stage \
		$(RTL_DIR)/if_stage.sv \
		$(TB_DIR)/tb_if_stage.sv
	cd $(BUILD_DIR) && vvp tb_if_stage
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_if_stage \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/if_stage.sv \
		$(TB_DIR)/tb_if_stage.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_if_stage*.cpp | grep -v __ALL) > Vtb_if_stage__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_if_stage.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_if_stage Vtb_if_stage__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_if_stage
endif

# Test ID stage
test_id: $(BUILD_DIR)
	@echo "=== Testing ID Stage ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_id_stage \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/id_stage.sv \
		$(TB_DIR)/tb_id_stage.sv
	cd $(BUILD_DIR) && vvp tb_id_stage
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_id_stage \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/id_stage.sv \
		$(TB_DIR)/tb_id_stage.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_id_stage*.cpp | grep -v __ALL) > Vtb_id_stage__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_id_stage.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_id_stage Vtb_id_stage__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_id_stage
endif

# Test EX stage
test_ex: $(BUILD_DIR)
	@echo "=== Testing EX Stage ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_ex_stage \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/div_newton_raphson.sv \
		$(RTL_DIR)/ex_stage.sv \
		$(TB_DIR)/tb_ex_stage.sv
	cd $(BUILD_DIR) && vvp tb_ex_stage
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_ex_stage \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/div_newton_raphson.sv \
		$(RTL_DIR)/ex_stage.sv \
		$(TB_DIR)/tb_ex_stage.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_ex_stage*.cpp | grep -v __ALL) > Vtb_ex_stage__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_ex_stage.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_ex_stage Vtb_ex_stage__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_ex_stage
endif

# Test WB stage
test_wb: $(BUILD_DIR)
	@echo "=== Testing WB Stage ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_wb_stage \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/wb_stage.sv \
		$(TB_DIR)/tb_wb_stage.sv
	cd $(BUILD_DIR) && vvp tb_wb_stage
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_wb_stage \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/wb_stage.sv \
		$(TB_DIR)/tb_wb_stage.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_wb_stage*.cpp | grep -v __ALL) > Vtb_wb_stage__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_wb_stage.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_wb_stage Vtb_wb_stage__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_wb_stage
endif

# Test Forwarding Unit
test_fwd: $(BUILD_DIR)
	@echo "=== Testing Forwarding Unit ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_forwarding_unit \
		$(RTL_DIR)/forwarding_unit.sv \
		$(TB_DIR)/tb_forwarding_unit.sv
	cd $(BUILD_DIR) && vvp tb_forwarding_unit
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_forwarding_unit \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/forwarding_unit.sv \
		$(TB_DIR)/tb_forwarding_unit.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_forwarding_unit*.cpp | grep -v __ALL) > Vtb_forwarding_unit__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_forwarding_unit.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_forwarding_unit Vtb_forwarding_unit__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_forwarding_unit
endif

# Test Hazard Detection Unit
test_hazard: $(BUILD_DIR)
	@echo "=== Testing Hazard Detection Unit ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_hazard_detection_unit \
		$(RTL_DIR)/hazard_detection_unit.sv \
		$(TB_DIR)/tb_hazard_detection_unit.sv
	cd $(BUILD_DIR) && vvp tb_hazard_detection_unit
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_hazard_detection_unit \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/hazard_detection_unit.sv \
		$(TB_DIR)/tb_hazard_detection_unit.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_hazard_detection_unit*.cpp | grep -v __ALL) > Vtb_hazard_detection_unit__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_hazard_detection_unit.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_hazard_detection_unit Vtb_hazard_detection_unit__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_hazard_detection_unit
endif

# Test IF/ID Pipeline Registers
test_if_id_regs: $(BUILD_DIR)
	@echo "=== Testing IF/ID Pipeline Registers ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_if_id_regs \
		$(RTL_DIR)/if_id_regs.sv \
		$(TB_DIR)/tb_if_id_regs.sv
	cd $(BUILD_DIR) && vvp tb_if_id_regs
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_if_id_regs \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/if_id_regs.sv \
		$(TB_DIR)/tb_if_id_regs.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_if_id_regs*.cpp | grep -v __ALL) > Vtb_if_id_regs__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_if_id_regs.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_if_id_regs Vtb_if_id_regs__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_if_id_regs
endif

# Test ID/EX Pipeline Registers
test_id_ex_regs: $(BUILD_DIR)
	@echo "=== Testing ID/EX Pipeline Registers ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_id_ex_regs \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/id_ex_regs.sv \
		$(TB_DIR)/tb_id_ex_regs.sv
	cd $(BUILD_DIR) && vvp tb_id_ex_regs
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_id_ex_regs \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/id_ex_regs.sv \
		$(TB_DIR)/tb_id_ex_regs.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_id_ex_regs*.cpp | grep -v __ALL) > Vtb_id_ex_regs__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_id_ex_regs.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_id_ex_regs Vtb_id_ex_regs__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_id_ex_regs
endif

# Test EX/MEM Pipeline Registers
test_ex_mem_regs: $(BUILD_DIR)
	@echo "=== Testing EX/MEM Pipeline Registers ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_ex_mem_regs \
		$(RTL_DIR)/ex_mem_regs.sv \
		$(TB_DIR)/tb_ex_mem_regs.sv
	cd $(BUILD_DIR) && vvp tb_ex_mem_regs
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_ex_mem_regs \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/ex_mem_regs.sv \
		$(TB_DIR)/tb_ex_mem_regs.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_ex_mem_regs*.cpp | grep -v __ALL) > Vtb_ex_mem_regs__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_ex_mem_regs.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_ex_mem_regs Vtb_ex_mem_regs__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_ex_mem_regs
endif

# Test MEM/WB Pipeline Registers
test_mem_wb_regs: $(BUILD_DIR)
	@echo "=== Testing MEM/WB Pipeline Registers ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_mem_wb_regs \
		$(RTL_DIR)/mem_wb_regs.sv \
		$(TB_DIR)/tb_mem_wb_regs.sv
	cd $(BUILD_DIR) && vvp tb_mem_wb_regs
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_mem_wb_regs \
		-Mdir $(BUILD_DIR) \
		$(RTL_DIR)/mem_wb_regs.sv \
		$(TB_DIR)/tb_mem_wb_regs.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_mem_wb_regs*.cpp | grep -v __ALL) > Vtb_mem_wb_regs__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_mem_wb_regs.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_mem_wb_regs Vtb_mem_wb_regs__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_mem_wb_regs
endif

# Test CPU integration
test_cpu: $(BUILD_DIR)
	@echo "=== Testing CPU Integration ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_riscv32i_cpu \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/register_file.sv \
		$(RTL_DIR)/if_stage.sv \
		$(RTL_DIR)/id_stage.sv \
		$(RTL_DIR)/div_newton_raphson.sv \
		$(RTL_DIR)/ex_stage.sv \
		$(RTL_DIR)/mem_stage.sv \
		$(RTL_DIR)/wb_stage.sv \
		$(RTL_DIR)/if_id_regs.sv \
		$(RTL_DIR)/id_ex_regs.sv \
		$(RTL_DIR)/ex_mem_regs.sv \
		$(RTL_DIR)/mem_wb_regs.sv \
		$(RTL_DIR)/hazard_detection_unit.sv \
		$(RTL_DIR)/forwarding_unit.sv \
		../rtl/cache/icache.sv \
		../rtl/cache/dcache.sv \
		$(RTL_DIR)/riscv32i_cpu.sv \
		$(TB_DIR)/axi_memory.sv \
		$(TB_DIR)/tb_riscv32i_cpu.sv
	cd $(BUILD_DIR) && vvp tb_riscv32i_cpu
	@echo "Waveform: $(BUILD_DIR)/dump.vcd"
else ifeq ($(SIM),verilator)
	verilator --cc --trace -Wall -Wno-fatal --timing \
		--top-module tb_riscv32i_cpu \
		-Mdir $(BUILD_DIR) \
		-GUSE_EXTERNAL_CLK=1 \
		$(RTL_DIR)/riscv32i_pkg.sv \
		$(RTL_DIR)/register_file.sv \
		$(RTL_DIR)/if_stage.sv \
		$(RTL_DIR)/id_stage.sv \
		$(RTL_DIR)/div_newton_raphson.sv \
		$(RTL_DIR)/ex_stage.sv \
		$(RTL_DIR)/mem_stage.sv \
		$(RTL_DIR)/wb_stage.sv \
		$(RTL_DIR)/if_id_regs.sv \
		$(RTL_DIR)/id_ex_regs.sv \
		$(RTL_DIR)/ex_mem_regs.sv \
		$(RTL_DIR)/mem_wb_regs.sv \
		$(RTL_DIR)/hazard_detection_unit.sv \
		$(RTL_DIR)/forwarding_unit.sv \
		../rtl/cache/icache.sv \
		../rtl/cache/dcache.sv \
		$(RTL_DIR)/riscv32i_cpu.sv \
		$(TB_DIR)/axi_memory.sv \
		$(TB_DIR)/uart_lite.sv \
		$(TB_DIR)/timer.sv \
		$(TB_DIR)/tb_riscv32i_cpu.sv \
		--exe $(TB_DIR)/sim_main.cpp
	@echo "Compiling with Verilator..."
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_riscv32i_cpu*.cpp | grep -v __ALL | grep -v sim_main) > Vtb_riscv32i_cpu__ALL.cpp
	cd $(BUILD_DIR) && $(MAKE) -f Vtb_riscv32i_cpu.mk VL_USER_OBJS=sim_main.o VM_TIMING=1 -j \
		verilated.o verilated_vcd_c.o verilated_timing.o verilated_threads.o sim_main.o Vtb_riscv32i_cpu__ALL.o
	@echo "Linking executable..."
	cd $(BUILD_DIR) && g++ -o Vtb_riscv32i_cpu \
		Vtb_riscv32i_cpu__ALL.o sim_main.o verilated.o verilated_vcd_c.o verilated_timing.o verilated_threads.o
	@echo "Build complete. Run with: make run_cpu MEM_FILE=<path/to/file.mem>"
endif

# Run CPU simulation with a given .mem file
# Usage: make run_cpu MEM_FILE=../software/workload/.../coremark.mem
run_cpu:
	$(BUILD_DIR)/Vtb_riscv32i_cpu +mem_file=$(MEM_FILE)

# Security subsystem standalone testbench
SECURITY_BUILD_DIR ?= obj_dir_security
VERILATOR_PYTHON3 ?= /usr/bin/python3

test_security_subsystem:
	../software/build_security_subsystem_cpu.sh
	verilator --cc --build --timing -Wall -Wno-fatal \
		-Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ -Wno-SYNCASYNCNET \
		--top-module tb_security_subsystem \
		-Mdir $(SECURITY_BUILD_DIR) \
		-MAKEFLAGS PYTHON3=$(VERILATOR_PYTHON3) \
		../rtl/core/riscv32i_pkg.sv \
		../rtl/core/register_file.sv \
		../rtl/core/basic_btb.sv \
		../rtl/core/btb.sv \
		../rtl/core/gshare_predictor.sv \
		../rtl/core/gshare.sv \
		../rtl/core/if_stage.sv \
		../rtl/core/id_stage.sv \
		../rtl/core/div_newton_raphson.sv \
		../rtl/core/ex_stage.sv \
		../rtl/core/mem_stage.sv \
		../rtl/core/wb_stage.sv \
		../rtl/core/if_id_regs.sv \
		../rtl/core/id_ex_regs.sv \
		../rtl/core/ex_mem_regs.sv \
		../rtl/core/mem_wb_regs.sv \
		../rtl/core/hazard_detection_unit.sv \
		../rtl/core/forwarding_unit.sv \
		../rtl/core/riscv32i_cpu.sv \
		../rtl/noc/noc_pkg.sv \
		../rtl/noc/security_subsystem_programmable.sv \
		tb_security_subsystem.sv \
		--exe verilator_main_tb_security_subsystem.cpp

run_security_subsystem: test_security_subsystem
	./$(SECURITY_BUILD_DIR)/Vtb_security_subsystem

clean_security_subsystem:
	rm -rf $(SECURITY_BUILD_DIR)

# Clean
clean:
	rm -rf $(BUILD_DIR)
	rm -f *.vcd *.fst

# Test dram_ctrl
test_dram_ctrl: $(BUILD_DIR)
	@echo "=== Testing DRAM Controller ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_dram_ctrl \
		$(MEM_DIR)/dram_ctrl.sv \
		../rtl/cache/bram_sdp.sv \
		$(TB_DIR)/tb_dram_ctrl.sv
	cd $(BUILD_DIR) && vvp tb_dram_ctrl
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_dram_ctrl \
		-Mdir $(BUILD_DIR) \
		$(MEM_DIR)/dram_ctrl.sv \
		../rtl/cache/bram_sdp.sv \
		$(TB_DIR)/tb_dram_ctrl.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_dram_ctrl*.cpp | grep -v __ALL) > Vtb_dram_ctrl__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_dram_ctrl.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_dram_ctrl Vtb_dram_ctrl__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_dram_ctrl
endif

# Test mem_ctrl_top (4-master integration)
test_mem_ctrl_top: $(BUILD_DIR)
	@echo "=== Testing Memory Controller Top (4-master) ==="
ifeq ($(SIM),iverilog)
	iverilog -g2012 -o $(BUILD_DIR)/tb_mem_ctrl_top \
		$(MEM_DIR)/dram_ctrl.sv \
		$(MEM_DIR)/axi_arbiter.sv \
		$(MEM_DIR)/mem_ctrl_top.sv \
		../rtl/cache/bram_sdp.sv \
		$(TB_DIR)/tb_mem_ctrl_top.sv
	cd $(BUILD_DIR) && vvp tb_mem_ctrl_top
else ifeq ($(SIM),verilator)
	verilator --cc --timing -Wall -Wno-fatal \
		--top-module tb_mem_ctrl_top \
		-Mdir $(BUILD_DIR) \
		$(MEM_DIR)/dram_ctrl.sv \
		$(MEM_DIR)/axi_arbiter.sv \
		$(MEM_DIR)/mem_ctrl_top.sv \
		../rtl/cache/bram_sdp.sv \
		$(TB_DIR)/tb_mem_ctrl_top.sv \
		--main
	cd $(BUILD_DIR) && /usr/bin/python3 /usr/local/share/verilator/bin/verilator_includer \
		-DVL_INCLUDE_OPT=include \
		$$(ls Vtb_mem_ctrl_top*.cpp | grep -v __ALL) > Vtb_mem_ctrl_top__ALL.cpp
	cd $(BUILD_DIR) && make -f Vtb_mem_ctrl_top.mk -j 1
	cd $(BUILD_DIR) && g++ -o Vtb_mem_ctrl_top Vtb_mem_ctrl_top__ALL.o verilated.o verilated_timing.o verilated_threads.o
	$(BUILD_DIR)/Vtb_mem_ctrl_top
endif

.DEFAULT_GOAL := all
