/* RAVEN SoC - system-level accelerator test, part 2: control & integration
 *  1. error handling: M=0, misaligned address, DMA outside DMEM, W1C clear
 *  2. interrupt-driven completion through the INTC (mcause = M ext irq)
 *  3. CPU DMEM traffic while the DMA is active (bus arbitration / freeze)
 *  4. START while busy is ignored; cycle counter populated
 * main() returns 0 on success, otherwise the number of the failing check. */
#include <stdint.h>
#include "raven.h"
#include "raven_accel.h"

static int8_t  A[64] __attribute__((aligned(4)));
static int8_t  B[64] __attribute__((aligned(4)));
static int32_t C[64];
static volatile uint32_t irq_count, irq_cause;
static acc_op_t op = {A, B, 0, C, 8, 8, 8, 0, 0};

void trap_handler(uint32_t mcause, uint32_t mepc)
{
  (void)mepc;
  irq_cause = mcause;
  irq_count++;
  REG32(ACC_IRQ) = 1;                 /* W1C: clears the interrupt source */
}

static uint32_t go(uint32_t m, uint32_t flags)
{
  op.m = m; op.flags = flags;
  acc_start(&op);
  return acc_wait();
}

int main(void)
{
  for (int i = 0; i < 64; i++) { A[i] = (int8_t)(i * 7 - 100); B[i] = (int8_t)(50 - i * 3); }

  /* 1. errors */
  if (go(0, 0) != (ACC_ST_DONE | ACC_ST_ERR)) return 1;
  op.a = (int8_t *)A + 2;
  if (go(8, 0) != (ACC_ST_DONE | ACC_ST_ERR)) return 2;
  op.a = (void *)0x00020000;
  if (go(8, 0) != (ACC_ST_DONE | ACC_ST_ERR)) return 3;
  op.a = A;
  REG32(ACC_STATUS) = ACC_ST_DONE | ACC_ST_ERR;
  if (REG32(ACC_STATUS) != 0) return 4;
  REG32(ACC_IRQ) = 1;

  /* 2. interrupt-driven completion */
  REG32(INTC_ENABLE) = IRQ_SRC_ACC;
  __asm__ volatile("csrw mie, %0" :: "r"(0x800));
  __asm__ volatile("csrsi mstatus, 0x8");
  op.m = 8; op.flags = ACC_CTRL_IRQEN;
  acc_start(&op);
  for (uint32_t t = 0; irq_count == 0; t++)
    if (t > 10000) return 5;
  if (irq_cause != 0x8000000Bu || irq_count != 1) return 6;
  if (acc_check(&op)) return 7;
  __asm__ volatile("csrci mstatus, 0x8");

  /* 3. CPU uses DMEM while the DMA streams operands/results (C[0..31]) */
  volatile int32_t *scratch = &C[48];
  op.m = 4; op.flags = 0;
  acc_start(&op);
  int32_t sum = 0;
  for (int i = 0; i < 16; i++) { scratch[i & 7] = i; sum += scratch[i & 7]; }
  acc_wait();
  if (sum != 120 || acc_check(&op)) return 8;

  /* 4. START while busy is ignored */
  for (int i = 0; i < 64; i++) C[i] = 0x5A5A5A5A;
  op.m = 2;
  acc_start(&op);
  REG32(ACC_C_ADDR) = (uint32_t)&C[32];
  REG32(ACC_CTRL)   = ACC_CTRL_START;
  acc_wait();
  if (acc_check(&op) || (uint32_t)C[32] != 0x5A5A5A5A) return 9;
  if (REG32(ACC_CYCLES) == 0) return 10;
  return 0;
}
