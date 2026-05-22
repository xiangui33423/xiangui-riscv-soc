#include "Vtb_security_subsystem.h"
#include "verilated.h"
#include <cstdio>

int main(int argc, char **argv) {
    std::setbuf(stdout, nullptr);
    std::setbuf(stderr, nullptr);
    Verilated::commandArgs(argc, argv);
    Vtb_security_subsystem *top = new Vtb_security_subsystem;

    while (!Verilated::gotFinish()) {
        top->eval();
        Verilated::timeInc(1);
    }

    top->final();
    delete top;
    return 0;
}
