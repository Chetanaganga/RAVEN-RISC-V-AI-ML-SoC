/* RAVEN SoC - INT8 neural-network inference demo (2-layer MLP, batch 8)
 *
 *   H = requant(ReLU(X*W1 + b1), MLP_SHIFT1)   -> accelerator (INT8 output)
 *   Y = H*W2 + b2                               -> accelerator (INT32 output)
 *   class[i] = argmax_j Y[i][j]                 -> CPU
 *
 * The same network is then executed purely in software on the RV32I core
 * (software multiply - no M extension), one sample at a time, and compared
 * with the accelerated result. Cycle counts are measured with mcycle and
 * stored in mlp_results[] for the testbench / Python golden comparison:
 *   [0] magic 0x4D4C5031  [1] hw cycles  [2] sw cycles  [3] mismatches
 *   [4] accelerator cycles layer 1        [5] accelerator cycles layer 2
 * Note: DMEM is 1 KiB, so buffers are kept minimal (row-wise software path).
 */
#include <stdint.h>
#include "raven.h"
#include "raven_accel.h"
#include "mlp_data.h"

int8_t   mlp_hidden[64] __attribute__((aligned(4)));
int32_t  mlp_logits[64];
uint8_t  mlp_class[8];
uint32_t mlp_results[6];

static acc_op_t l1 = {MLP_X, MLP_W1, MLP_B1, mlp_hidden, 8, 8, 8,
                      ACC_CTRL_BIAS | ACC_CTRL_RELU | ACC_CTRL_INT8, MLP_SHIFT1};
static acc_op_t l2 = {mlp_hidden, MLP_W2, MLP_B2, mlp_logits, 8, 8, 8, ACC_CTRL_BIAS, 0};

static inline uint32_t rdcycle(void)
{
  uint32_t c;
  __asm__ volatile("csrr %0, mcycle" : "=r"(c));
  return c;
}

static uint32_t argmax(const int32_t *row)
{
  uint32_t best = 0;
  for (uint32_t j = 1; j < 8; j++)
    if (row[j] > row[best]) best = j;
  return best;
}

int main(void)
{
  /* ---------------- accelerated inference ---------------- */
  uint32_t t0 = rdcycle();
  acc_start(&l1);
  if (acc_wait() != ACC_ST_DONE) return 1;
  mlp_results[4] = acc_cycles();
  acc_start(&l2);
  if (acc_wait() != ACC_ST_DONE) return 2;
  mlp_results[5] = acc_cycles();
  for (uint32_t i = 0; i < 8; i++) mlp_class[i] = (uint8_t)argmax(&mlp_logits[i * 8]);
  uint32_t t1 = rdcycle();

  /* ---------------- software-only inference (per sample) ---------------- */
  uint32_t mism = 0;
  int8_t  h[8] __attribute__((aligned(4)));
  int32_t y[8];
  acc_op_t s2 = l2;
  s2.a = h;
  uint32_t t2 = rdcycle();
  for (uint32_t i = 0; i < 8; i++) {
    for (uint32_t j = 0; j < 8; j++) h[j] = (int8_t)sw_ref_elem(&l1, i, j);
    for (uint32_t j = 0; j < 8; j++) y[j] = sw_ref_elem(&s2, 0, j);
    uint32_t cls = argmax(y);
    /* compare with the accelerator (outside the timed work would be fairer,
     * but the comparison is a handful of cycles next to the MACs) */
    for (uint32_t j = 0; j < 8; j++) {
      mism += (h[j] != mlp_hidden[i * 8 + j]);
      mism += (y[j] != mlp_logits[i * 8 + j]);
    }
    mism += (cls != mlp_class[i]);
  }
  uint32_t t3 = rdcycle();

  mlp_results[0] = 0x4D4C5031;
  mlp_results[1] = t1 - t0;
  mlp_results[2] = t3 - t2;
  mlp_results[3] = mism;
  REG32(SYS_GPIO) = mlp_class[0];
  return mism ? 3 : 0;
}
