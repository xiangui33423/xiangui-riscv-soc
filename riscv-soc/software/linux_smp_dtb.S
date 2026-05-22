.option norvc
.section .rodata
.align 3
.globl fw_dtb
fw_dtb:
    .incbin "software/minimal_linux_smp.dtb"
