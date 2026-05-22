#include "Vtb_debug.h"
#include "verilated.h"
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_debug* top = new Vtb_debug;
    while (!Verilated::gotFinish()) top->eval();
    delete top;
    return 0;
}
