# RAVEN AI/ML Accelerator Architecture (`rtl/accelerator/`)

**RANA** (RAVEN Neural Accelerator) computes one INT8 matrix-multiply tile with
fused post-processing:

```
C[M×N] = post( A[M×K] · B[K×N] (+ bias[N]) ),   1 ≤ M, K, N ≤ 8
post   = sat32(bias add) → optional ReLU → optional INT8 requantisation
```

It is a bus master (DMA) on the SoC bus and a CSR slave for the CPU
([register map](register_map.md#accelerator-0x4000_0000)).

## 1. Block diagram

```mermaid
flowchart LR
  CSR[register_interface<br/>CTRL STATUS ADDR DIMS QUANT IRQ CYCLES ID] --> CTL
  CTL[accelerator_controller<br/>FSM + DMA sequencer<br/>+ skewed feeder]
  CTL <-->|RSB master| DMEM[(DMEM)]
  CTL -->|word writes| AB[(activation_buffer<br/>A 8x8 INT8)]
  CTL -->|word writes| WB[(weight_buffer<br/>B 8x8 INT8 + bias 8xINT32)]
  AB -->|"a_row[i] = A[i][t-i]"| SA
  WB -->|"b_col[j] = B[t-j][j]"| SA
  SA[systolic_array<br/>8x8 processing_element<br/>mac_unit: 8x8 signed mult + 20-bit acc]
  SA -->|row select| PP["8 lanes: activation_unit<br/>(sat. bias add, ReLU)<br/>→ quantization_unit"]
  WB -->|bias| PP
  PP --> RB[(result_buffer<br/>one row)]
  RB -->|DMA writes| CTL
  CSR -. irq .-> INTC[INTC]
```

## 2. 8 × 8 systolic data flow (output stationary)

```mermaid
flowchart LR
  a0["A row 0<br/>(skew 0)"] --> P00[PE 0,0] --> P01[PE 0,1] --> P0x[...] --> P07[PE 0,7]
  a1["A row 1<br/>(skew 1)"] --> P10[PE 1,0] --> P11[PE 1,1] --> P1x[...] --> P17[PE 1,7]
  ax[...] --> Px0[...]
  a7["A row 7<br/>(skew 7)"] --> P70[PE 7,0] --> P71[PE 7,1] --> P7x[...] --> P77[PE 7,7]
  b0["B col 0 (skew 0)"] --> P00 --> P10 --> Px0 --> P70
  b1["B col 1 (skew 1)"] --> P01 --> P11 --> P71
  b7["B col 7 (skew 7)"] --> P07 --> P17 --> P77
```

* Every PE has one 8-bit register for `a` (passed right), one for `b` (passed
  down) and a 20-bit accumulator that stays in place.
* At compute step `t` the feeder drives row *i* with `A[i][t−i]` and column *j*
  with `B[t−j][j]` (zero outside `0 ≤ k < K`). PE(*i*,*j*) therefore sees
  `A[i][k]·B[k][j]` with `k = t − i − j` and accumulates `C[i][j]` in place.
* The array needs **M + N + K − 2** compute cycles (22 for 8×8×8); no output
  drain is needed because results are read directly from the accumulators,
  one row (8 values) at a time through a row multiplexer.

## 3. Arithmetic

| Stage | Width | Behaviour |
|---|---|---|
| Inputs | INT8 signed | two's complement −128..127 |
| Product | 16 bit signed | exact |
| Accumulator | 20 bit signed (`ACC_W`, baseline 32) | exact for K ≤ 8 (max \|Σ\| = 131 072 < 2¹⁹) |
| Bias add | 33-bit add → saturate to INT32 | never wraps |
| ReLU | INT32 | `max(0, y)` |
| Requantisation | INT32 → INT8 | `sat8((y + 2^(s−1)) >>> s)` for s > 0, `sat8(y)` for s = 0; round half toward +∞ |

The Python model [`software/python_reference/raven_ref.py`](../software/python_reference/raven_ref.py)
implements exactly these semantics and is used as the golden reference.

## 4. Controller sequence and latency

```mermaid
stateDiagram-v2
  [*] --> IDLE
  IDLE --> LOAD_A: START & config valid
  IDLE --> DONE: START & invalid (ERR)
  LOAD_A --> LOAD_B: 2M words read
  LOAD_B --> LOAD_BIAS: 2K words read & BIAS_EN
  LOAD_B --> CLEAR: 2K words read & !BIAS_EN
  LOAD_BIAS --> CLEAR: N words read
  CLEAR --> COMPUTE
  COMPUTE --> POST: M+N+K-2 steps
  POST --> WRITE: capture post-processed row i
  WRITE --> POST: row written, i < M-1
  WRITE --> DONE: last row written
  DONE --> IDLE: STATUS.DONE, IRQ pending
  note right of LOAD_A: any DMA error -> DONE with ERR
```

Cycle count reported in `CYCLES` (no DMA wait states):

```
cycles = 2 + 2M + 2K + (BIAS_EN ? N : 0) + (M + N + K − 2) + M · (1 + W)
W      = N (INT32 output)  or  ceil(N/4) (INT8 output)
```

| Operation | Formula | Measured (`ACC_CYCLES` in the MLP demo) |
|---|---|---|
| 8×8×8, bias, ReLU, INT8 out | 2+16+16+8+22+8·3 = **88** | **88** |
| 8×8×8, bias, INT32 out | 2+16+16+8+22+8·9 = **136** | **136** |

Of the 88 cycles only 22 are array compute: the design is bound by the single
32-bit DMA port (operand load 40 cycles, result write 24 cycles). See
[ppa_analysis.md](ppa_analysis.md) for the throughput discussion.

## 5. Error handling

`STATUS.ERR` (with DONE) is set and no result is written when: M, K or N is 0
or greater than 8; A/B/C (or BIAS when enabled) is not word aligned; or any
DMA access falls outside DMEM (detected per access – partial operand loads may
have happened, but C is never written). All three cases are covered by tests.

## 6. Interface to software

See the bare-metal driver [`software/firmware/raven_accel.c`](../software/firmware/raven_accel.c):
`acc_start()` programs addresses, DIMS, QUANT and writes `CTRL = mode | START`;
`acc_wait()` polls `STATUS.BUSY`; interrupt-driven completion uses INTC source 0.
