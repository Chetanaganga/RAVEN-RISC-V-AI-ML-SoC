"""Generate accelerator test vectors from the NumPy golden model.

Vector file format (whitespace separated hex tokens), one test = 3 lines:
  CFG : name_id m k n relu bias int8 shift a_addr b_addr c_addr bias_addr expect_err
  IN  : 40 words  (A: 16 words @0x10000, B: 16 words @0x10040, bias: 8 words @0x10080)
  EXP : 64 words  (C region @0x10100 after the operation; initial value = sentinel)
Test names are written to a side file (<out>.names) in the same order.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np

from raven_ref import AccelConfig, accel_compute, output_words, pack_int8_matrix

A_ADDR, B_ADDR, BIAS_ADDR, C_ADDR = 0x10000, 0x10040, 0x10080, 0x10100


def sentinel() -> list[int]:
    return [0xC0DE0000 | i for i in range(64)]


def make(name, cfg, a, b, bias, addrs=None, expect_err=False):
    a_addr, b_addr, c_addr, bias_addr = addrs or (A_ADDR, B_ADDR, C_ADDR, BIAS_ADDR)
    words_in = pack_int8_matrix(a) + pack_int8_matrix(b) + [int(v) & 0xFFFFFFFF for v in bias]
    if expect_err:
        exp = sentinel()
    else:
        res = accel_compute(a, b, bias, cfg)
        exp = output_words(res, cfg, sentinel())
    cfgw = [cfg.m, cfg.k, cfg.n, int(cfg.relu), int(cfg.bias_en), int(cfg.out_int8), cfg.shift,
            a_addr, b_addr, c_addr, bias_addr, int(expect_err)]
    return name, cfgw, words_in, exp


def rand_i8(rng, shape):
    return rng.integers(-128, 128, size=shape, dtype=np.int64)


def build(seed: int, n_random: int):
    rng = np.random.default_rng(seed)
    tests = []
    full = AccelConfig(8, 8, 8)
    z = np.zeros(8, dtype=np.int64)

    # ---- directed corner cases ----
    tests.append(make("zeros", full, np.zeros((8, 8)), np.zeros((8, 8)), z))
    tests.append(make("identity", full, rand_i8(rng, (8, 8)), np.eye(8, dtype=np.int64), z))
    tests.append(make("max_neg_x_neg", full, np.full((8, 8), -128), np.full((8, 8), -128), z))
    tests.append(make("max_pos_x_neg", full, np.full((8, 8), 127), np.full((8, 8), -128), z))
    tests.append(make("max_pos_x_pos", full, np.full((8, 8), 127), np.full((8, 8), 127), z))
    tests.append(make("alt_sign", full, np.where(np.indices((8, 8)).sum(0) % 2, 127, -128),
                      np.where(np.indices((8, 8)).sum(0) % 2, -128, 127), z))
    big = np.array([2**31 - 1, -(2**31), 2**31 - 100, -(2**31) + 100, 0, 1, -1, 2**30])
    tests.append(make("bias_saturation", AccelConfig(8, 8, 8, bias_en=True),
                      np.full((8, 8), 127), np.full((8, 8), 127), big))
    tests.append(make("bias_saturation_neg", AccelConfig(8, 8, 8, bias_en=True),
                      np.full((8, 8), -128), np.full((8, 8), 127), big))
    tests.append(make("relu_only", AccelConfig(8, 8, 8, relu=True), rand_i8(rng, (8, 8)),
                      rand_i8(rng, (8, 8)), z))
    for sh in (0, 1, 7, 8, 15, 16, 31):
        tests.append(make(f"quant_shift{sh}", AccelConfig(8, 8, 8, out_int8=True, shift=sh),
                          rand_i8(rng, (8, 8)), rand_i8(rng, (8, 8)), z))
    # rounding ties: acc = +/-(2^(s-1)) multiples
    a = np.zeros((8, 8)); a[:, 0] = np.arange(-4, 4)
    b = np.zeros((8, 8)); b[0, :] = 1
    tests.append(make("quant_round_ties", AccelConfig(8, 8, 8, out_int8=True, shift=1), a, b, z))
    tests.append(make("int8_relu_bias", AccelConfig(8, 8, 8, True, True, True, 6),
                      rand_i8(rng, (8, 8)), rand_i8(rng, (8, 8)),
                      rng.integers(-5000, 5000, 8)))

    # ---- every shape 1..8 x 1..8 x 1..8 ----
    for m in range(1, 9):
        for k in range(1, 9):
            for n in range(1, 9):
                cfg = AccelConfig(m, k, n, relu=bool(rng.integers(2)), bias_en=bool(rng.integers(2)),
                                  out_int8=bool(rng.integers(2)), shift=int(rng.integers(0, 12)))
                tests.append(make(f"shape_{m}x{k}x{n}", cfg, rand_i8(rng, (8, 8)),
                                  rand_i8(rng, (8, 8)), rng.integers(-2**20, 2**20, 8)))

    # ---- random modes incl. full-range bias / shifts ----
    for i in range(n_random):
        cfg = AccelConfig(int(rng.integers(1, 9)), int(rng.integers(1, 9)), int(rng.integers(1, 9)),
                          relu=bool(rng.integers(2)), bias_en=bool(rng.integers(2)),
                          out_int8=bool(rng.integers(2)), shift=int(rng.integers(0, 32)))
        bias = rng.integers(-(2**31), 2**31, 8) if rng.integers(4) == 0 else rng.integers(-3000, 3000, 8)
        tests.append(make(f"random_{i}", cfg, rand_i8(rng, (8, 8)), rand_i8(rng, (8, 8)), bias))

    # ---- error handling (C region must stay untouched) ----
    a, b = rand_i8(rng, (8, 8)), rand_i8(rng, (8, 8))
    tests.append(make("err_misaligned_a", full, a, b, z, (A_ADDR + 2, B_ADDR, C_ADDR, BIAS_ADDR), True))
    tests.append(make("err_misaligned_c", full, a, b, z, (A_ADDR, B_ADDR, C_ADDR + 1, BIAS_ADDR), True))
    tests.append(make("err_out_of_range_b", full, a, b, z, (A_ADDR, 0x20000, C_ADDR, BIAS_ADDR), True))
    # dims 0 and 9 must be rejected (the model refuses them, so build these by hand)
    for nm, (m, k, n) in {"err_m0": (0, 8, 8), "err_k9": (8, 9, 8), "err_n0": (8, 8, 0)}.items():
        words_in = pack_int8_matrix(a) + pack_int8_matrix(b) + [0] * 8
        tests.append((nm, [m, k, n, 0, 0, 0, 0, A_ADDR, B_ADDR, C_ADDR, BIAS_ADDR, 1],
                      words_in, sentinel()))
    return tests


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--seed", type=int, default=2024)
    ap.add_argument("--random", type=int, default=300)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    tests = build(args.seed, args.random)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with open(args.out, "w") as f, open(str(args.out) + ".names", "w") as fn:
        for i, (name, cfgw, win, exp) in enumerate(tests):
            f.write(" ".join(f"{v:x}" for v in [i] + cfgw) + "\n")
            f.write(" ".join(f"{w:08x}" for w in win) + "\n")
            f.write(" ".join(f"{w:08x}" for w in exp) + "\n")
            fn.write(f"{i} {name}\n")
    print(f"wrote {len(tests)} accelerator test vectors to {args.out}")


if __name__ == "__main__":
    main()
