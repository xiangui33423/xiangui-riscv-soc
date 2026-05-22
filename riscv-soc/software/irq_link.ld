OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
    RAM : ORIGIN = 0x00000000, LENGTH = 64K
}

SECTIONS {
    .text 0x00000000 : {
        *(.text.start)
        . = ALIGN(4);
        *(.text.trap)
        . = ALIGN(4);
        *(.text*)
    } > RAM

    .rodata : { *(.rodata*) } > RAM
    .data : { *(.data*) } > RAM
    .bss : { *(.bss*) *(COMMON) } > RAM
    __stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
