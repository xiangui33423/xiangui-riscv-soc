#include "Vtb_l2_linux_16core_boot.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>

int main(int argc, char **argv) {
    std::setbuf(stdout, nullptr);
    std::setbuf(stderr, nullptr);
    Verilated::commandArgs(argc, argv);
    Vtb_l2_linux_16core_boot *top = new Vtb_l2_linux_16core_boot;
    std::uint64_t cycles = 0;

    top->clk = 0;
    top->rst_n = 0;
    top->eval();

    while (!Verilated::gotFinish()) {
        top->clk = 0;
        top->eval();
        Verilated::timeInc(1);

        if (cycles == 10)
            top->rst_n = 1;

        top->clk = 1;
        top->eval();
        Verilated::timeInc(1);
        ++cycles;
    }
    delete top;
    return 0;
}
