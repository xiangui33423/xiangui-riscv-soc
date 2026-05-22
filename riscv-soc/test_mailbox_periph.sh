#!/bin/bash
set -euo pipefail

echo "Compiling mailbox peripheral unit test..."
iverilog -g2012 -o sim/sim_mailbox_periph \
  rtl/noc/noc_pkg.sv \
  rtl/core/mailbox_noc.sv \
  testbench/tb_mailbox_noc.sv

echo "Running mailbox peripheral unit test..."
./sim/sim_mailbox_periph
