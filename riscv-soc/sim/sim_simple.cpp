#include "Vtb_simple.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_simple* top = new Vtb_simple;
    while (!Verilated::gotFinish()) {
        top->eval();
    }
    delete top;
    return 0;
}
