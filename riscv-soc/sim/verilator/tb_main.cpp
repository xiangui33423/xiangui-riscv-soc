// ============================================================================
// Verilator Testbench for RISC-V 32I CPU
// ============================================================================

#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vtb_riscv32i_cpu.h"
#include "Vtb_riscv32i_cpu___024root.h"
#include <iostream>
#include <fstream>
#include <vector>
#include <iomanip>
#include <cstdlib>
#include <cstdint>
#include <string>

#define RESET_VECTOR 0x00000000

int main(int argc, char** argv) {
    // Default simulation limit: 50M cycles. Set SIM_MAX_CYCLES=0 for no limit.
    uint64_t max_cycles = 50000000ULL;
    if (const char* env = std::getenv("SIM_MAX_CYCLES")) {
        try {
            max_cycles = std::stoull(env);
        } catch (...) {
            // Keep default on invalid env value.
        }
    }
    // max_cycles == 0 means no limit
    const uint64_t max_sim_time = (max_cycles == 0) ? UINT64_MAX : max_cycles * 2ULL;

    uint64_t diag_interval = 0;
    if (const char* env = std::getenv("SIM_DIAG_INTERVAL")) {
        try {
            diag_interval = std::stoull(env);
        } catch (...) {
            diag_interval = 0;
        }
    }
    const bool check_ifetch = (std::getenv("SIM_CHECK_IFETCH") != nullptr);

    // Build argc/argv to pass +mem_file=xxx to Verilator if a mem file is given
    std::string mem_file;
    std::string plusarg;
    std::vector<char*> new_argv;
    new_argv.push_back(argv[0]);

    if (argc > 1) {
        mem_file = argv[1];
        plusarg = "+mem_file=" + mem_file;
        new_argv.push_back(const_cast<char*>(plusarg.c_str()));
        // Pass remaining arguments through
        for (int i = 2; i < argc; i++) new_argv.push_back(argv[i]);
    }
    int new_argc = (int)new_argv.size();
    Verilated::commandArgs(new_argc, new_argv.data());

    // Create instance of our module
    Vtb_riscv32i_cpu* tb = new Vtb_riscv32i_cpu;

    // Trace DUMP ON (disabled for long simulations)
    // Verilated::traceEverOn(true);
    // VerilatedVcdC* tfp = new VerilatedVcdC;
    // tb->trace(tfp, 99);
    // tfp->open("dump.vcd");
    VerilatedVcdC* tfp = nullptr;  // Disabled for performance

    std::cout << "=== RISC-V 32I CPU Verilator Simulation ===" << std::endl;
    if (!mem_file.empty()) {
        std::cout << "Loading program from: " << mem_file << std::endl;
    }
    std::cout << "Max cycles: " << (max_cycles == 0 ? "unlimited" : std::to_string(max_cycles)) << std::endl;
    if (diag_interval > 0) {
        std::cout << "Diag interval: " << diag_interval << " cycles" << std::endl;
    }
    std::cout << std::endl;

    // Initialize signals
    tb->ext_clk = 0;
    tb->ext_rst_n = 0;  // Assert reset
    tb->eval();

    // Simulation main loop
    unsigned long time_counter = 0;
    bool done = false;
    uint32_t last_pc = 0;
    uint64_t same_pc_cycles = 0;
    bool stuck_reported = false;

    // Apply reset for 10 clock cycles
    for (int i = 0; i < 20; i++) {
        tb->ext_clk = !tb->ext_clk;
        tb->eval();
        // if (tfp) tfp->dump(time_counter++);
        time_counter++;
    }

    // Release reset
    tb->ext_rst_n = 1;
    tb->eval();
    // if (tfp) tfp->dump(time_counter++);
    time_counter++;

    std::cout << "Reset released, CPU starting..." << std::endl;

    while (time_counter < max_sim_time && !done && !Verilated::gotFinish()) {
        // Toggle clock
        tb->ext_clk = !tb->ext_clk;

        // Evaluate model
        tb->eval();

        // Dump trace (disabled)
        // if (tfp) tfp->dump(time_counter);

        // Sample PC on high clock to avoid duplicate edge samples.
        if (tb->ext_clk) {
            const uint64_t cycle = time_counter / 2;
            const uint32_t pc = tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_if_stage__DOT__pc_reg;

            if (check_ifetch) {
                const uint32_t if_pc = tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__if_id_pc;
                const uint32_t if_inst = tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__if_id_inst;
                const bool if_valid = tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__if_id_valid;
                if (if_valid && ((if_pc & 0x3U) == 0U)) {
                    const uint32_t idx = if_pc >> 2;
                    if (idx < 262144U) {
                        const uint32_t expected = tb->rootp->tb_riscv32i_cpu__DOT__imem__DOT__mem[idx];
                        if (if_inst != expected) {
                            std::cout << "[ifetch-mismatch] cycle=" << cycle
                                      << " pc=0x" << std::hex << std::setw(8) << std::setfill('0') << if_pc
                                      << " got=0x" << std::setw(8) << if_inst
                                      << " exp=0x" << std::setw(8) << expected
                                      << std::dec << std::endl;
                            done = true;
                        }
                    }
                }
            }

            if (pc == last_pc) same_pc_cycles++;
            else same_pc_cycles = 0;
            last_pc = pc;

            if (same_pc_cycles > 0 && (same_pc_cycles % 2000ULL) == 0ULL) {
                std::cout << "[stall] cycle=" << cycle
                          << " pc=0x" << std::hex << std::setw(8) << std::setfill('0') << pc
                          << std::dec
                          << " mem_state=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__state_curr)
                          << " mem_next=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__state_next)
                          << " mem_we_hold=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__we_hold)
                          << " ex_mem_read=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_mem_read)
                          << " ex_mem_write=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_mem_write)
                          << " d_rvalid=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__d_axi_rvalid)
                          << " mem_rvalid=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__mem_axi_rvalid)
                          << std::endl;
            }

            // 程序结束后通常陷入死循环，PC 长时间不变则认为已完成
            if (same_pc_cycles > 10000ULL) {
                std::cout << "[SIM] PC stuck at 0x" << std::hex << std::setw(8)
                          << std::setfill('0') << pc << std::dec
                          << " for " << same_pc_cycles << " cycles, stopping." << std::endl;
                std::cout << "[SIM] dbg: if_id_inst=0x"
                          << std::hex << std::setw(8) << std::setfill('0')
                          << tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__if_id_inst
                          << std::dec
                          << " mem_busy=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_hazard__DOT__mem_busy)
                          << " mem_state=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__state_curr)
                          << " ex_mem_valid=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_valid)
                          << " ex_mem_read=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_mem_read)
                          << " ex_mem_write=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_mem_write)
                          << " ex_mem_addr=0x"
                          << std::hex << std::setw(8) << std::setfill('0')
                          << tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_alu_result
                          << std::dec
                          << " mem_data_valid=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__mem_data_valid)
                          << std::endl;
                std::cout << "[SIM] dbg: if_req_pending="
                          << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_if_stage__DOT__req_pending)
                          << " if_r_fire=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_if_stage__DOT__r_fire)
                          << " if_pending_discard=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_if_stage__DOT__pending_discard)
                          << " if_skid=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_if_stage__DOT__skid_has_data)
                          << std::endl;
                done = true;
            }

            if (diag_interval > 0 && !stuck_reported && same_pc_cycles > 1000000ULL) {
                stuck_reported = true;
                std::cout << "[diag] possible stall: cycle=" << cycle
                          << " pc=0x" << std::hex << std::setw(8) << std::setfill('0') << pc
                          << std::dec
                          << " mem_busy=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_hazard__DOT__mem_busy)
                          << " mem_state=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__state_curr)
                          << " ex_mem_read=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_mem_read)
                          << " ex_mem_valid=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_valid)
                          << " load_misalign=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__load_misalign)
                          << " store_misalign=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_mem_stage__DOT__store_misalign)
                          << " ex_mem_addr=0x" << std::hex << std::setw(8) << std::setfill('0') << tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__ex_mem_alu_result
                          << std::dec
                          << " jalr_hzd=" << static_cast<int>(tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__u_hazard__DOT__jalr_data_hazard)
                          << " if_id_inst=0x" << std::hex << std::setw(8) << std::setfill('0') << tb->rootp->tb_riscv32i_cpu__DOT__dut__DOT__if_id_inst
                          << std::dec << std::endl;
            }

            if (diag_interval > 0 && (cycle % diag_interval == 0)) {
                std::cout << "[diag] cycle=" << cycle
                          << " pc=0x" << std::hex << std::setw(8) << std::setfill('0') << pc
                          << std::dec << " same_pc=" << same_pc_cycles << std::endl;
            }
        }

        time_counter++;
    }

    std::cout << "\nSimulation finished at cycle " << (time_counter/2) << std::endl;

    if (time_counter >= max_sim_time) {
        std::cout << "WARNING: Simulation reached maximum time limit" << std::endl;
    }

    // Cleanup
    if (tfp) {
        tfp->close();
        delete tfp;
    }
    delete tb;

    // std::cout << "\nWaveform saved to dump.vcd" << std::endl;

    return 0;
}
