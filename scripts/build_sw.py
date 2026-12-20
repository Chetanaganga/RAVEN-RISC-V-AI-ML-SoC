#!/usr/bin/env python3
"""Build RAVEN bare-metal software (assembly tests or C firmware).

Produces in --out:
  <name>.elf  <name>.lst (disassembly)  <name>.imem.hex  <name>.dmem.hex
The .hex files contain one 32-bit little-endian word per line and are loaded
by the SoC testbench through the program-load port (IMEM / DMEM).

Toolchain: first of riscv-none-elf-, riscv32-unknown-elf-, riscv64-unknown-elf-
found on PATH (override with RISCV_PREFIX).
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COMMON = ROOT / "software" / "common"


def find_prefix() -> str:
    if os.environ.get("RISCV_PREFIX"):
        return os.environ["RISCV_PREFIX"]
    for p in ("riscv-none-elf-", "riscv32-unknown-elf-", "riscv64-unknown-elf-"):
        if shutil.which(p + "gcc"):
            return p
    sys.exit("ERROR: no RISC-V GCC found (set RISCV_PREFIX or add it to PATH)")


def run(cmd: list[str]) -> None:
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        print(" ".join(cmd))
        print(r.stdout + r.stderr)
        sys.exit(f"ERROR: command failed ({r.returncode})")


def bin_to_hex(binfile: Path, hexfile: Path) -> int:
    data = binfile.read_bytes() if binfile.exists() else b""
    data += b"\0" * (-len(data) % 4)
    words = [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]
    hexfile.write_text("".join(f"{w:08x}\n" for w in words))
    return len(words)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("sources", nargs="+", type=Path)
    ap.add_argument("--name", required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--crt0", action="store_true", help="link the C runtime (crt0.S)")
    ap.add_argument("-O", dest="opt", default="s")
    ap.add_argument("-D", dest="defines", action="append", default=[])
    args = ap.parse_args()

    pre = find_prefix()
    args.out.mkdir(parents=True, exist_ok=True)
    elf = args.out / f"{args.name}.elf"
    srcs = [str(s) for s in args.sources]
    if args.crt0:
        srcs = [str(COMMON / "crt0.S"), *srcs, str(COMMON / "mini_libc.c")]
    cflags = ["-march=rv32i_zicsr", "-mabi=ilp32", f"-O{args.opt}", "-g",
              "-ffreestanding", "-fno-builtin", "-nostdlib", "-nostartfiles",
              "-Wall", "-Wextra", f"-I{COMMON}", f"-I{ROOT / 'software' / 'firmware'}", "-T", str(COMMON / "link.ld"),
              "-Wl,--gc-sections", "-ffunction-sections", "-fdata-sections"]
    cflags += [f"-D{d}" for d in args.defines]
    run([pre + "gcc", *cflags, *srcs, "-o", str(elf), "-lgcc"])

    with open(args.out / f"{args.name}.lst", "w") as f:
        r = subprocess.run([pre + "objdump", "-d", "-M", "no-aliases", str(elf)],
                           capture_output=True, text=True)
        f.write(r.stdout)
    run([pre + "objcopy", "-O", "binary", "-j", ".text", str(elf), str(args.out / "imem.bin")])
    run([pre + "objcopy", "-O", "binary", "-j", ".data", str(elf), str(args.out / "dmem.bin")])
    ni = bin_to_hex(args.out / "imem.bin", args.out / f"{args.name}.imem.hex")
    nd = bin_to_hex(args.out / "dmem.bin", args.out / f"{args.name}.dmem.hex")
    for b in ("imem.bin", "dmem.bin"):
        (args.out / b).unlink(missing_ok=True)
    if ni > 512 or nd > 256:
        sys.exit(f"ERROR: image too large (imem={ni} words, dmem={nd} words, limits 512/256)")
    print(f"built {args.name}: imem={ni*4} B ({ni} words), dmem init={nd*4} B")


if __name__ == "__main__":
    main()
