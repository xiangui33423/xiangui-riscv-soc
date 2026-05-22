#include "Vtb_l2_linux_smp_boot.h"
#include "verilated.h"
#include <cstdio>

int main(int argc, char **argv) {
    std::setbuf(stdout, nullptr);
    std::setbuf(stderr, nullptr);
    Verilated::commandArgs(argc, argv);
    Vtb_l2_linux_smp_boot *top = new Vtb_l2_linux_smp_boot;

    while (!Verilated::gotFinish()) {
        top->eval();
        Verilated::timeInc(1);
    }

    top->final();
    delete top;
    return 0;
}
