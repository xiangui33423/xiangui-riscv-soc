// ============================================================================
// Verilator C++ wrapper
// ============================================================================

#include "Vtb_riscv32i_cpu.h"
#include "verilated.h"
// #include "verilated_vcd_c.h"  // VCD tracing disabled for performance

// Required by Verilator for timing
double sc_time_stamp() {
    return 0;
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    // contextp->traceEverOn(true);  // disabled for performance

    const std::unique_ptr<Vtb_riscv32i_cpu> top{new Vtb_riscv32i_cpu{contextp.get()}};

    // // VCD trace disabled for performance (re-enable for debugging)
    // VerilatedVcdC* tfp = new VerilatedVcdC;
    // top->trace(tfp, 99);
    // tfp->open("dump.vcd");

    // Initialize signals
    top->ext_clk = 0;
    top->ext_rst_n = 0;

    while (!contextp->gotFinish() && contextp->time() < 100000000000ULL) {
        // Release reset after 100 time units (10 clock cycles)
        if (contextp->time() == 100) {
            top->ext_rst_n = 1;
        }

        // Toggle clock every 5 time units (100MHz)
        if ((contextp->time() % 5) == 0) {
            top->ext_clk = !top->ext_clk;
        }

        top->eval();

        // tfp->dump(contextp->time());  // disabled

        contextp->timeInc(1);
    }

    top->final();

    // tfp->close();
    // delete tfp;

    return 0;
}
