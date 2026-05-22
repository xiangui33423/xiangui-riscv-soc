#include "Vtb_l2_cpu_noc_opensbi_coherent_amoadd.h"
#include "verilated.h"

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_l2_cpu_noc_opensbi_coherent_amoadd *top = new Vtb_l2_cpu_noc_opensbi_coherent_amoadd;

    while (!Verilated::gotFinish()) {
        top->eval();
        Verilated::timeInc(1);
    }

    top->final();
    delete top;
    return 0;
}
