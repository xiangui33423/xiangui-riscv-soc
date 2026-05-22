#include "Vtb_hello.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_hello* top = new Vtb_hello;

    while (!Verilated::gotFinish()) {
        top->eval();
    }

    delete top;
    return 0;
}
