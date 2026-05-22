#!/bin/bash
# Build and run hello world on RV64 CPU

set -e

echo "=== RV64 CPU Hello World Test ==="

# Check for RISC-V toolchain
if ! command -v riscv64-unknown-elf-gcc &> /dev/null; then
    echo "Error: riscv64-unknown-elf-gcc not found"
    echo "Please install RISC-V toolchain first"
    exit 1
fi

# Compile hello world
cd software/workload/ucas-cod/benchmark/simple_test/hello
make clean
make

# Convert to hex format
riscv64-unknown-elf-objcopy -O binary hello.elf hello.bin
hexdump -v -e '1/1 "%02x\n"' hello.bin > hello.hex

echo "Compilation complete: hello.hex"
