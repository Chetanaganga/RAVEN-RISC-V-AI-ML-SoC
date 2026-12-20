/* RAVEN SoC linker script: Harvard layout.
 * IMEM 2 KiB @ 0x00000000 : code only (.text) - not readable by loads.
 * DMEM 1 KiB @ 0x00010000 : constants, data, bss, stack (top of DMEM).
 * Both memories are filled through the external program-load port,
 * so .data/.rodata are placed directly at their run addresses (VMA = LMA).
 */
OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
  IMEM (rx)  : ORIGIN = 0x00000000, LENGTH = 2K
  DMEM (rw)  : ORIGIN = 0x00010000, LENGTH = 1K
}

SECTIONS
{
  .text : {
    KEEP(*(.text.init))
    *(.text .text.*)
  } > IMEM

  .data : {
    . = ALIGN(4);
    *(.rodata .rodata.* .srodata .srodata.*)
    *(.data .data.* .sdata .sdata.*)
    . = ALIGN(4);
  } > DMEM

  .bss (NOLOAD) : {
    . = ALIGN(4);
    __bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    __bss_end = .;
  } > DMEM

  __stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
  __global_pointer$ = ORIGIN(DMEM) + 0x800;
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}
