/* RAVEN SoC - C runtime startup: stack, gp, bss clear, trap vector, main() */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  .option push
  .option norelax
  la   gp, __global_pointer$
  .option pop
  la   sp, __stack_top
  la   t0, trap_entry
  csrw mtvec, t0
  la   t0, __bss_start
  la   t1, __bss_end
1:
  bgeu t0, t1, 2f
  sw   zero, 0(t0)
  addi t0, t0, 4
  j    1b
2:
  call main
  /* main's return value: 0 -> PASS, otherwise FAIL code */
  li   t0, SYS_TEST_STATUS
  li   t1, TEST_PASS
  beqz a0, 3f
  ori  t1, a0, 0x200
3:
  sw   t1, 0(t0)
4:
  j    4b

/* Trap entry: save caller-saved registers and call the C handler
 * void trap_handler(uint32_t mcause, uint32_t mepc) (weak default). */
  .align 2
  .globl trap_entry
trap_entry:
  addi sp, sp, -64
  sw   ra,  0(sp)
  sw   t0,  4(sp)
  sw   t1,  8(sp)
  sw   t2, 12(sp)
  sw   a0, 16(sp)
  sw   a1, 20(sp)
  sw   a2, 24(sp)
  sw   a3, 28(sp)
  sw   a4, 32(sp)
  sw   a5, 36(sp)
  sw   a6, 40(sp)
  sw   a7, 44(sp)
  sw   t3, 48(sp)
  sw   t4, 52(sp)
  sw   t5, 56(sp)
  sw   t6, 60(sp)
  csrr a0, mcause
  csrr a1, mepc
  call trap_handler
  lw   ra,  0(sp)
  lw   t0,  4(sp)
  lw   t1,  8(sp)
  lw   t2, 12(sp)
  lw   a0, 16(sp)
  lw   a1, 20(sp)
  lw   a2, 24(sp)
  lw   a3, 28(sp)
  lw   a4, 32(sp)
  lw   a5, 36(sp)
  lw   a6, 40(sp)
  lw   a7, 44(sp)
  lw   t3, 48(sp)
  lw   t4, 52(sp)
  lw   t5, 56(sp)
  lw   t6, 60(sp)
  addi sp, sp, 64
  mret

  .weak trap_handler
trap_handler:
  /* unexpected trap: report FAIL code 0x300 | mcause[7:0] */
  li   t0, SYS_TEST_STATUS
  andi a0, a0, 0xFF
  ori  a0, a0, 0x300
  sw   a0, 0(t0)
5:
  j    5b
