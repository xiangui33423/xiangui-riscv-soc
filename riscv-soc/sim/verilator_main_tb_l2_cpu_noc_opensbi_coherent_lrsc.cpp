#include "Vtb_l2_cpu_noc_opensbi_coherent_lrsc.h"
#include "verilated.h"

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_l2_cpu_noc_opensbi_coherent_lrsc *top = new Vtb_l2_cpu_noc_opensbi_coherent_lrsc;

    while (!Verilated::gotFinish()) {
        top->eval();
        Verilated::timeInc(1);
    }

    top->final();
    delete top;
    return 0;
}
