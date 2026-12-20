/* RAVEN SoC - system-level accelerator test, part 1: numerical results
 *  1. 8x8x8 INT32 + bias                      (incl. -128 x -128 products)
 *  2. 8x8x8 INT8 + bias + ReLU + requant
 *  3. odd shapes 3x5x6 (INT32, ReLU) / 7x2x5 (INT8), no writes outside C
 * Each result is compared with the bit-exact CPU software reference.
 * main() returns 0 on success, otherwise the number of the failing check. */
#include <stdint.h>
#include "raven.h"
#include "raven_accel.h"

static int8_t  A[64] __attribute__((aligned(4)));
static int8_t  B[64] __attribute__((aligned(4)));
static int32_t BIAS[8];
static int32_t C[64];
static acc_op_t op = {A, B, BIAS, C, 8, 8, 8, 0, 0};

static uint32_t run(uint32_t m, uint32_t k, uint32_t n, uint32_t flags, uint32_t shift)
{
  op.m = m; op.k = k; op.n = n; op.flags = flags; op.shift = shift;
  acc_start(&op);
  if (acc_wait() != ACC_ST_DONE) return 1;
  return acc_check(&op);
}

static void fill_c(void) { for (int i = 0; i < 64; i++) C[i] = (int32_t)0xDEADBEEF; }

int main(void)
{
  uint32_t lcg = 12345u;
  if (REG32(ACC_ID) != 0x52414E41u) return 1;
  for (int i = 0; i < 64; i++) {
    lcg = lcg * 1103515245u + 12345u;
    A[i] = (int8_t)(lcg >> 16);
    B[i] = (int8_t)(lcg >> 24);
  }
  A[0] = -128; B[0] = -128; A[1] = -128; B[8] = -128;     /* extreme products */
  for (int j = 0; j < 8; j++) BIAS[j] = (int32_t)(lcg * (j + 1)) >> 12;

  if (run(8, 8, 8, ACC_CTRL_BIAS, 0)) return 2;
  if (run(8, 8, 8, ACC_CTRL_BIAS | ACC_CTRL_RELU | ACC_CTRL_INT8, 9)) return 3;
  fill_c();
  if (run(3, 5, 6, ACC_CTRL_RELU, 0)) return 4;
  if ((uint32_t)C[6] != 0xDEADBEEF || (uint32_t)C[3 * 8] != 0xDEADBEEF) return 5;
  fill_c();
  if (run(7, 2, 5, ACC_CTRL_INT8, 2)) return 6;
  if (((int8_t *)C)[5] != 0 || ((int8_t *)C)[7] != 0) return 7;   /* zero padding */
  if ((uint32_t)C[7 * 2] != 0xDEADBEEF) return 8;                 /* row 7 untouched */
  return 0;
}
