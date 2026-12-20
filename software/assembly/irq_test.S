/* RAVEN directed test: machine external interrupts through the INTC.
 *  1. software interrupt (INTC SWI) while MIE=1
 *  2. masking: pending SWI with mstatus.MIE=0 is visible in mip but not taken,
 *     taken immediately after MIE is set
 *  3. timer interrupt interrupting a running computation loop; the loop
 *     result must be unaffected (precise interrupt, correct mepc)
 * Handler bookkeeping: s1 = #irqs, s2 = last mcause, s3 = INTC ACTIVE. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  la   t0, handler
  csrw mtvec, t0
  li   s1, 0
  li   s0, INTC_BASE
  li   s4, SYS_BASE
  li   t0, 0x800
  csrw mie, t0                      /* MEIE */

  /* ---- 1. software interrupt ---- */
  li   t0, IRQ_SRC_SW
  sw   t0, 0x04(s0)                 /* INTC enable SW */
  csrsi mstatus, 0x8                /* MIE = 1 */
  li   t0, 1
  sw   t0, 0x08(s0)                 /* raise SWI */
  nop
  nop
  nop
  CHECK s1, 1
  CHECK s2, 0x8000000B
  CHECK s3, IRQ_SRC_SW

  /* ---- 2. masking ---- */
  csrci mstatus, 0x8                /* MIE = 0 */
  li   t0, 1
  sw   t0, 0x08(s0)                 /* raise SWI again */
  nop
  nop
  csrr t1, mip
  CHECK t1, 0x800                   /* MEIP visible */
  CHECK s1, 1                       /* but not taken */
  csrsi mstatus, 0x8                /* enable -> taken now */
  nop
  CHECK s1, 2

  /* ---- 3. timer interrupt during a loop ---- */
  li   t0, IRQ_SRC_TIMER
  sw   t0, 0x04(s0)                 /* enable only timer */
  sw   zero, 0x0C(s4)               /* TIMER_CNT = 0 */
  li   t0, 40
  sw   t0, 0x10(s4)                 /* TIMER_CMP */
  li   t0, 1
  sw   t0, 0x14(s4)                 /* TIMER_CTRL enable */
  li   t2, 0                        /* sum 1..100 while the timer fires */
  li   t3, 100
1: add  t2, t2, t3
  addi t3, t3, -1
  bnez t3, 1b
  CHECK t2, 5050
  CHECK s1, 3
  CHECK s3, IRQ_SRC_TIMER
  /* timer was disabled by the handler: no further interrupts */
  li   t3, 50
2: addi t3, t3, -1
  bnez t3, 2b
  CHECK s1, 3
  j pass

  .align 2
handler:
  csrr s2, mcause
  lw   s3, 0x0C(s0)                 /* INTC ACTIVE */
  addi s1, s1, 1
  andi t5, s3, IRQ_SRC_SW
  beqz t5, 1f
  sw   zero, 0x08(s0)               /* clear SWI */
1:
  andi t5, s3, IRQ_SRC_TIMER
  beqz t5, 2f
  sw   zero, 0x14(s4)               /* disable timer */
2:
  mret

  TEST_EPILOGUE
