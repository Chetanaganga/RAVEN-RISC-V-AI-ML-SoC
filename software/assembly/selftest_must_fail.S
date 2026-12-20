/* RAVEN regression self-test: this program MUST be reported as FAIL.
 * It proves that the self-checking infrastructure (CHECK macro, TEST_STATUS
 * register, testbench result parsing) really detects a wrong result. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  li   a0, 2
  addi a0, a0, 2
  CHECK a0, 5                     /* deliberately wrong expectation */
  j pass
  TEST_EPILOGUE
