#include "Vtb_l2_linux_boot.h"
#include "verilated.h"

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_l2_linux_boot *top = new Vtb_l2_linux_boot;

    while (!Verilated::gotFinish()) {
        top->eval();
        Verilated::timeInc(1);
    }

    top->final();
    delete top;
    return 0;
}
