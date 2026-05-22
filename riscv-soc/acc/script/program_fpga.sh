/opt/Xilinx_2024.2/Vivado/2024.2/bin/vivado -nojournal -nolog -mode batch \
        -source $1 -notrace \
        -tclargs $2 $3
