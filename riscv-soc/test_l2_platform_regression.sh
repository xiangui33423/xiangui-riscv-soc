#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

TESTS=(
  "./test_shared_l3_coherent_writeback.sh"
  "./test_shared_l3_coherence_dir.sh"
  "./test_mailbox_periph.sh"
  "./test_l2_noc_mailbox.sh"
  "./test_l2_noc_mailbox_irq.sh"
  "./test_l2_noc_mailbox_parallel.sh"
  "./test_l2_noc_shared_ipi.sh"
  "./test_l2_noc_hsm_boot.sh"
  "./test_l2_noc_opensbi_hsm.sh"
  "./test_l2_noc_opensbi_smp.sh"
  "./test_l2_noc_opensbi_sharedmem.sh"
  "./test_l2_noc_opensbi_coherent_sharedmem.sh"
  "./test_l2_cpu_exception.sh"
  "./test_l2_cpu_isa_emul.sh"
  "./test_csr_trap_smoke.sh"
  "./test_smode_trap_smoke.sh"
  "./test_sv39_smoke.sh"
  "./test_l2_cpu_external_irq.sh"
  "./test_l2_cpu_software_irq.sh"
  "./test_l2_cpu_timer_irq.sh"
  "./test_l2_cpu_sbi_timer.sh"
  "./test_l2_cpu_opensbi_fw.sh"
  "./test_l2_cpu_opensbi_hsm.sh"
  "./test_l2_cpu_opensbi_fw_dram.sh"
)

echo "=== L2 platform regression ==="
echo "Root: $ROOT_DIR"
echo "Test count: ${#TESTS[@]}"

for test_script in "${TESTS[@]}"; do
  echo
  echo ">>> Running ${test_script#./}"
  (cd "$ROOT_DIR" && bash "$test_script")
done

echo
echo "✅ L2 platform regression passed (${#TESTS[@]} tests)"
