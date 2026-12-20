"""RAVEN accelerator golden reference model (NumPy).

Bit-exact model of the RTL datapath:
    acc  = A[M x K] @ B[K x N]                (INT8 x INT8 -> exact integer)
    y    = sat32(acc + bias)   (bias optional, per output column)
    y    = max(0, y)           (optional ReLU)
    q    = sat8(round_half_up(y / 2**shift))  (optional INT8 requantisation)

The rounding used by quantization_unit.sv is: (y + 2**(shift-1)) >> shift
with an arithmetic (floor) shift, i.e. round-half-towards-+inf.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

INT32_MIN, INT32_MAX = -(2**31), 2**31 - 1
DIM = 8


@dataclass
class AccelConfig:
    m: int
    k: int
    n: int
    relu: bool = False
    bias_en: bool = False
    out_int8: bool = False
    shift: int = 0

    def validate(self) -> None:
        for name in ("m", "k", "n"):
            v = getattr(self, name)
            if not 1 <= v <= DIM:
                raise ValueError(f"{name}={v} outside 1..{DIM}")
        if not 0 <= self.shift <= 31:
            raise ValueError("shift outside 0..31")


def sat(x: np.ndarray, lo: int, hi: int) -> np.ndarray:
    return np.clip(x, lo, hi)


def requantize(y: np.ndarray, shift: int) -> np.ndarray:
    y = y.astype(np.int64)
    if shift > 0:
        y = (y + (1 << (shift - 1))) >> shift
    return sat(y, -128, 127)


def accel_compute(a: np.ndarray, b: np.ndarray, bias: np.ndarray | None,
                  cfg: AccelConfig) -> np.ndarray:
    """Return the M x N result (int64 array holding INT32 or INT8 values)."""
    cfg.validate()
    a = np.asarray(a, dtype=np.int64)[: cfg.m, : cfg.k]
    b = np.asarray(b, dtype=np.int64)[: cfg.k, : cfg.n]
    acc = a @ b
    if cfg.bias_en:
        acc = sat(acc + np.asarray(bias, dtype=np.int64)[: cfg.n], INT32_MIN, INT32_MAX)
    if cfg.relu:
        acc = np.maximum(acc, 0)
    if cfg.out_int8:
        acc = requantize(acc, cfg.shift)
    return acc


# ----------------------------------------------------------------------------
# Memory-image helpers matching the accelerator DMA layout
# ----------------------------------------------------------------------------
def pack_int8_matrix(mat: np.ndarray) -> list[int]:
    """8x8 INT8 matrix -> 16 little-endian 32-bit words (row pitch 8 bytes)."""
    full = np.zeros((DIM, DIM), dtype=np.int64)
    full[: mat.shape[0], : mat.shape[1]] = mat
    words = []
    for r in range(DIM):
        for w in range(2):
            v = 0
            for byte in range(4):
                v |= (int(full[r, w * 4 + byte]) & 0xFF) << (8 * byte)
            words.append(v)
    return words


def output_words(result: np.ndarray, cfg: AccelConfig, region: list[int]) -> list[int]:
    """Apply the accelerator's writes for `result` onto a copy of the 64-word C region."""
    out = list(region)
    for i in range(cfg.m):
        if cfg.out_int8:
            nwords = 1 if cfg.n <= 4 else 2
            for w in range(nwords):
                v = 0
                for byte in range(4):
                    j = w * 4 + byte
                    e = int(result[i, j]) if j < cfg.n else 0
                    v |= (e & 0xFF) << (8 * byte)
                out[i * 2 + w] = v
        else:
            for j in range(cfg.n):
                out[i * 8 + j] = int(result[i, j]) & 0xFFFFFFFF
    return out


@dataclass
class AccelTest:
    name: str
    cfg: AccelConfig
    a: np.ndarray
    b: np.ndarray
    bias: np.ndarray = field(default_factory=lambda: np.zeros(DIM, dtype=np.int64))
