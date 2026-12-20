#!/usr/bin/env python3
"""RAVEN SoC flow driver: lint / sim / regression / synth / reports.

Every step returns a non-zero exit status on failure and writes logs under
build/ and summaries under verification/results/ or synthesis/reports/.

  python3 scripts/raven_flow.py lint
  python3 scripts/raven_flow.py sim            # quick smoke: unit + accel + 1 SoC test
  python3 scripts/raven_flow.py regression [--seeds N]
  python3 scripts/raven_flow.py synth [--variant final|baseline]
  python3 scripts/raven_flow.py ppa            # baseline vs optimised synthesis comparison

Tools are taken from PATH: iverilog/vvp, verilator, yosys, a RISC-V GCC
(riscv-none-elf- / riscv32-unknown-elf- / riscv64-unknown-elf-) and python3.
"""
from __future__ import annotations

import argparse
import datetime as dt
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
RESULTS = ROOT / "verification" / "results"
PYREF = ROOT / "software" / "python_reference"
PY = sys.executable

ASM_TESTS = ["alu_test", "branch_test", "loadstore_test", "hazard_test", "csr_trap_test", "irq_test",
             "accel_quick_test"]
C_TESTS = ["accel_soc_test", "accel_sys_test", "mlp_demo"]


# ----------------------------------------------------------------------------- helpers
def rtl_files() -> list[str]:
    return [str(ROOT / l.strip()) for l in (ROOT / "rtl" / "rtl_files.f").read_text().splitlines()
            if l.strip()]


def need(tool: str) -> str:
    path = shutil.which(tool)
    if not path:
        sys.exit(f"ERROR: required tool '{tool}' not found on PATH (see README: Installing dependencies)")
    return path


def _scrub(text: str) -> str:
    """Make logs machine-independent: replace local absolute paths of the
    repository, home directory and temp directory with placeholders."""
    subs = [(str(ROOT), "<repo>"), (str(short_path(ROOT)), "<repo>"),
            (str(Path.home()), "<home>"), (str(short_path(Path.home())), "<home>")]
    for a, b in subs:
        if a and a != ".":
            text = text.replace(a, b).replace(a.replace("\\", "/"), b)
    return text


def run(cmd: list[str], log: Path | None = None, cwd: Path | None = None, check: bool = True,
        env: dict | None = None) -> subprocess.CompletedProcess:
    r = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, cwd=cwd, env=env)
    if log:
        log.parent.mkdir(parents=True, exist_ok=True)
        log.write_text(_scrub(" ".join(str(c) for c in cmd) + "\n\n" + r.stdout + r.stderr))
    if check and r.returncode != 0:
        print(r.stdout[-3000:] + r.stderr[-3000:])
        sys.exit(f"ERROR: command failed ({r.returncode}): {' '.join(str(c) for c in cmd[:3])} ...")
    return r


def iverilog(top: str, sources: list[str], out: Path) -> None:
    need("iverilog")
    out.parent.mkdir(parents=True, exist_ok=True)
    run(["iverilog", "-g2012", "-o", str(out), "-s", top, *sources], log=out.with_suffix(".compile.log"))


def vvp(image: Path, args: list[str], log: Path) -> str:
    need("vvp")
    r = run(["vvp", "-n", str(image), *args], log=log, check=False)
    return r.stdout + r.stderr


def riscv_prefix() -> str:
    if os.environ.get("RISCV_PREFIX"):
        return os.environ["RISCV_PREFIX"]
    for p in ("riscv-none-elf-", "riscv32-unknown-elf-", "riscv64-unknown-elf-"):
        if shutil.which(p + "gcc"):
            return p
    sys.exit("ERROR: RISC-V GCC not found on PATH")


# ----------------------------------------------------------------------------- lint
def verilator_exe() -> str:
    for v in ("verilator", "verilator_bin"):        # OSS CAD Suite on Windows ships verilator_bin
        if shutil.which(v):
            return v
    sys.exit("ERROR: verilator not found on PATH")


def cmd_lint(_args) -> int:
    vl = verilator_exe()
    log = BUILD / "lint" / "verilator_lint.log"
    r = run([vl, "--lint-only", "-Wall", "--top-module", "raven_soc_top",
             str(ROOT / "rtl" / "lint_waivers.vlt"), *rtl_files()], log=log, check=False)
    warnings = len(re.findall(r"%Warning", r.stdout + r.stderr))
    errors = len(re.findall(r"%Error", r.stdout + r.stderr))
    print(f"[lint] verilator -Wall: {errors} errors, {warnings} warnings (log: {log.relative_to(ROOT)})")
    return 0 if (r.returncode == 0 and errors == 0 and warnings == 0) else 1


# ----------------------------------------------------------------------------- builds
def build_sw(name: str, sources: list[Path], crt0: bool) -> Path:
    out = BUILD / "sw" / name
    cmd = [PY, ROOT / "scripts" / "build_sw.py", "--name", name, "--out", out, *sources]
    if crt0:
        cmd.insert(2, "--crt0")
    run(cmd, log=out / "build.log")
    return out


def build_all_sw() -> dict[str, Path]:
    run([PY, PYREF / "mlp_model.py", "--header", ROOT / "software" / "firmware" / "mlp_data.h"],
        cwd=PYREF)
    outs = {}
    for t in ASM_TESTS + ["selftest_must_fail"]:
        outs[t] = build_sw(t, [ROOT / "software" / "assembly" / f"{t}.S"], crt0=False)
    for t in C_TESTS:
        outs[t] = build_sw(t, [ROOT / "software" / "firmware" / f"{t}.c",
                               ROOT / "software" / "firmware" / "raven_accel.c"], crt0=True)
    return outs


def compile_tbs() -> dict[str, Path]:
    tb = ROOT / "verification" / "testbench"
    allr = rtl_files()
    cpu = [f for f in allr if "/pkg/" in f.replace("\\", "/") or "/cpu/" in f.replace("\\", "/")]
    acc = [f for f in allr if re.search(r"/(pkg|accelerator)/|activation_buffer|weight_buffer|"
                                        r"result_buffer|register_interface", f.replace("\\", "/"))]
    imgs = {
        "unit": BUILD / "sim" / "tb_unit.vvp",
        "accel": BUILD / "sim" / "tb_accel.vvp",
        "core": BUILD / "sim" / "tb_core.vvp",
        "soc": BUILD / "sim" / "tb_soc.vvp",
    }
    iverilog("tb_unit_datapath", [str(ROOT / "rtl/accelerator/mac_unit.sv"),
                                  str(ROOT / "rtl/accelerator/quantization_unit.sv"),
                                  str(ROOT / "rtl/accelerator/activation_unit.sv"),
                                  str(tb / "tb_unit_datapath.sv")], imgs["unit"])
    iverilog("tb_ai_accelerator", acc + [str(tb / "tb_ai_accelerator.sv")], imgs["accel"])
    need("iverilog")
    imgs["accel32"] = BUILD / "sim" / "tb_accel_accw32.vvp"
    run(["iverilog", "-g2012", "-P", "tb_ai_accelerator.ACC_W=32", "-o", str(imgs["accel32"]),
         "-s", "tb_ai_accelerator", *acc, str(tb / "tb_ai_accelerator.sv")],
        log=imgs["accel32"].with_suffix(".compile.log"))
    iverilog("tb_riscv_core", cpu + [str(tb / "tb_riscv_core.sv")], imgs["core"])
    iverilog("tb_raven_soc", allr + [str(ROOT / "verification/assertions/raven_assertions.sv"),
                                     str(tb / "tb_raven_soc.sv")], imgs["soc"])
    return imgs


def nm_symbol(elf: Path, sym: str) -> str | None:
    r = run([riscv_prefix() + "nm", elf], check=False)
    for line in r.stdout.splitlines():
        p = line.split()
        if len(p) == 3 and p[2] == sym:
            return p[0]
    return None


# ----------------------------------------------------------------------------- SoC test
def run_soc_test(img: Path, name: str, sw: Path, logs: Path, cov: Path | None,
                 vcd: Path | None = None) -> dict:
    args = [f"+name={name}", f"+imem={sw / (name + '.imem.hex')}",
            f"+dmem={sw / (name + '.dmem.hex')}"]
    elf = sw / f"{name}.elf"
    lim = nm_symbol(elf, "__bss_end")
    if lim and (sw / f"{name}.dmem.hex").exists() and name in C_TESTS:
        args.append(f"+stack_limit={lim}")
    if name == "mlp_demo":
        args.append(f"+dump={sw / 'dmem_dump.hex'}")
    if cov:
        args.append(f"+cov={cov}")
    if vcd:
        args.append(f"+vcd={vcd}")
    out = vvp(img, args, logs / f"soc_{name}.log")
    m = re.search(r"RESULT (\S+) (PASS|FAIL) status=0x(\w+) cycles=(\d+) instret=(\d+) CPI=([\d.]+)", out)
    res = {"name": name, "pass": bool(m and m.group(2) == "PASS"),
           "cycles": int(m.group(4)) if m else 0, "instret": int(m.group(5)) if m else 0,
           "cpi": float(m.group(6)) if m else 0.0, "status": m.group(3) if m else "?"}
    if name == "mlp_demo" and res["pass"]:
        r = run([PY, PYREF / "compare_mlp.py", elf, sw / "dmem_dump.hex",
                 "--report", RESULTS / "mlp_demo_report.md"], log=logs / "mlp_golden_compare.log",
                cwd=PYREF, check=False)
        res["pass"] = r.returncode == 0
        res["note"] = next((l for l in r.stdout.splitlines() if "speed-up" in l), "").replace("[mlp] ", "")
    return res


# ----------------------------------------------------------------------------- commands
def cmd_sim(args) -> int:
    """Smoke simulation: unit tests, accelerator vectors, one CPU random seed, ALU + MLP SoC tests."""
    t0 = time.time()
    logs = BUILD / "sim" / "logs"
    imgs = compile_tbs()
    sw = build_all_sw()
    ok = True
    out = vvp(imgs["unit"], [], logs / "unit.log")
    ok &= "UNIT RESULT PASS" in out
    print("[sim] datapath unit tests :", "PASS" if "UNIT RESULT PASS" in out else "FAIL")
    vec = BUILD / "accel" / "accel_vectors.txt"
    run([PY, PYREF / "gen_accel_vectors.py", "--out", vec, "--random", "50"], cwd=PYREF)
    out = vvp(imgs["accel"], [f"+vectors={vec}"], logs / "accel.log")
    ok &= "ACCEL RESULT PASS" in out
    print("[sim] accelerator vectors :", "PASS" if "ACCEL RESULT PASS" in out else "FAIL")
    ok &= run_random_cpu(imgs["core"], [1], logs)[0]["pass"]
    for t in ("alu_test", "mlp_demo"):
        vcd = (BUILD / "sim" / f"{t}.vcd") if args.vcd else None
        r = run_soc_test(imgs["soc"], t, sw[t], logs, None, vcd)
        ok &= r["pass"]
        print(f"[sim] SoC {t:16s}: {'PASS' if r['pass'] else 'FAIL'} ({r['cycles']} cycles) {r.get('note','')}")
    print(f"[sim] {'PASS' if ok else 'FAIL'} in {time.time() - t0:.0f}s")
    return 0 if ok else 1


def run_random_cpu(img: Path, seeds: list[int], logs: Path) -> list[dict]:
    res = []
    for s in seeds:
        d = BUILD / "rand" / f"seed{s}"
        length = 300 + (s * 37) % 900
        stall = (s * 13) % 60
        g = run([PY, PYREF / "gen_random_program.py", "--seed", s, "--length", length, "--outdir", d],
                cwd=PYREF)
        out = vvp(img, [f"+prog={d / 'prog.hex'}", f"+trace={d / 'rtl_trace.txt'}",
                        f"+stores={d / 'rtl_stores.txt'}", f"+stall_pct={stall}", f"+seed={s}"],
                  d / "sim.log")
        c = run([PY, PYREF / "compare_traces.py", d / "expected_trace.txt", d / "rtl_trace.txt", "trace",
                 d / "expected_stores.txt", d / "rtl_stores.txt", "stores"], check=False)
        m = re.search(r"retired=(\d+) cycles=(\d+) CPI=([\d.]+) stores=(\d+) freeze_cycles=(\d+)", out)
        res.append({"seed": s, "pass": c.returncode == 0 and m is not None, "length": length,
                    "stall_pct": stall, "retired": int(m.group(1)) if m else 0,
                    "cycles": int(m.group(2)) if m else 0, "stores": int(m.group(4)) if m else 0,
                    "freeze": int(m.group(5)) if m else 0, "gen": g.stdout.strip()})
    with open(logs / "random_cpu.log", "w") as f:
        for r in res:
            f.write(f"{r}\n")
    return res


COV_BINS = {
    "CPU instruction classes": ["op_lui", "op_auipc", "op_jal", "op_jalr", "op_branch", "op_load",
                                "op_store", "op_imm", "op_reg", "op_system", "op_misc"],
    "CPU pipeline events": ["load_use", "redirect", "freeze", "fwd_mem_a", "fwd_wb_a", "fwd_mem_b",
                            "fwd_wb_b"],
    "CPU traps (mcause)": ["cause0", "cause1", "cause2", "cause3", "cause4", "cause5", "cause6",
                           "cause7", "cause11", "irq", "mret"],
    "Accelerator via CPU": ["acc_ops", "acc_int8", "acc_relu", "acc_bias", "acc_err", "dma_rd", "dma_wr"],
}


def coverage_report(cov_file: Path) -> tuple[str, int, int]:
    totals: dict[str, int] = {}
    for line in cov_file.read_text().splitlines():
        for kv in line.split():
            k, v = kv.split("=", 1)
            if k not in ("test",) and v.lstrip("-").isdigit():
                totals[k] = totals.get(k, 0) + int(v)
    md, hit, tot = [], 0, 0
    md.append("| Group | Bin | Hits |\n|---|---|---|")
    for grp, bins in COV_BINS.items():
        for b in bins:
            n = totals.get(b, 0)
            if b == "op_misc":
                continue                      # FENCE: no test needs it (documented)
            tot += 1
            hit += n > 0
            md.append(f"| {grp} | {b} | {n} |")
    return "\n".join(md), hit, tot


def cmd_regression(args) -> int:
    t0 = time.time()
    logs = RESULTS / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    for old in logs.iterdir():                  # keep gate-level logs (written by 'gls')
        if old.is_file() and not old.name.startswith("gls_"):
            old.unlink()
    imgs = compile_tbs()
    sw = build_all_sw()
    rows, ok = [], True

    # 1. lint
    lint_ok = cmd_lint(args) == 0
    shutil.copy(BUILD / "lint" / "verilator_lint.log", logs / "verilator_lint.log")
    rows.append(("Lint", "Verilator -Wall (documented waivers)", lint_ok, "0 warnings" if lint_ok else "see log"))
    ok &= lint_ok

    # 2. unit
    out = vvp(imgs["unit"], [], logs / "unit_datapath.log")
    m = re.search(r"UNIT RESULT (\w+) : (\d+) checks", out)
    u_ok = bool(m and m.group(1) == "PASS")
    rows.append(("Unit", "mac_unit (exhaustive), quantization_unit, activation_unit", u_ok,
                 f"{m.group(2) if m else 0} checks"))
    ok &= u_ok

    # 3. accelerator vs NumPy golden
    vec = BUILD / "accel" / "accel_vectors.txt"
    run([PY, PYREF / "gen_accel_vectors.py", "--out", vec, "--random", "300"], cwd=PYREF)
    for stall in (0, 40):
        out = vvp(imgs["accel"], [f"+vectors={vec}", f"+stall_pct={stall}", "+seed=7",
                                  f"+perf={BUILD / 'accel' / f'perf_stall{stall}.txt'}"],
                  logs / f"accel_vectors_stall{stall}.log")
        m = re.search(r"ACCEL RESULT (\w+) : (\d+) tests, (\d+) failures", out)
        c = re.search(r"COVERAGE (.*)", out)
        a_ok = bool(m and m.group(1) == "PASS")
        rows.append(("Accelerator", f"NumPy golden vectors, DMA wait states {stall}%", a_ok,
                     f"{m.group(2) if m else 0} tests; {c.group(1) if c else ''}"))
        ok &= a_ok
    out = vvp(imgs["accel32"], [f"+vectors={vec}", "+stall_pct=20", "+seed=3"],
              logs / "accel_vectors_baseline_accw32.log")
    m = re.search(r"ACCEL RESULT (\w+) : (\d+) tests, (\d+) failures", out)
    a_ok = bool(m and m.group(1) == "PASS")
    rows.append(("Accelerator", "Baseline config ACC_W=32 (PPA comparison), DMA wait states 20%", a_ok,
                 f"{m.group(2) if m else 0} tests"))
    ok &= a_ok
    seeds = list(range(1, args.seeds + 1))
    rres = run_random_cpu(imgs["core"], seeds, logs)
    npass = sum(r["pass"] for r in rres)
    rows.append(("CPU random", f"{len(seeds)} constrained-random programs vs Python ISS (trace + stores)",
                 npass == len(seeds), f"{npass}/{len(seeds)} pass, "
                 f"{sum(r['retired'] for r in rres)} instr retired, {sum(r['freeze'] for r in rres)} bus-stall cycles"))
    ok &= npass == len(seeds)

    # 5. SoC directed + firmware
    cov = logs / "soc_coverage.txt"
    soc = []
    for t in ASM_TESTS + C_TESTS:
        r = run_soc_test(imgs["soc"], t, sw[t], logs, cov)
        soc.append(r)
        rows.append(("SoC", t, r["pass"], f"{r['cycles']} cycles, {r['instret']} instr, CPI {r['cpi']:.3f} "
                     + r.get("note", "")))
        ok &= r["pass"]
    neg = run_soc_test(imgs["soc"], "selftest_must_fail", sw["selftest_must_fail"], logs, None)
    rows.append(("Sanity", "selftest_must_fail is reported as FAIL", not neg["pass"],
                 f"status 0x{neg['status']}"))
    ok &= not neg["pass"]

    # reports
    cov_md, hit, tot = coverage_report(cov)
    stamp = dt.datetime.now().strftime("%Y-%m-%d %H:%M")
    tools = " / ".join(run([t, v], check=False).stdout.splitlines()[0] if shutil.which(t) else f"{t}: n/a"
                       for t, v in (("iverilog", "-V"), (verilator_exe(), "--version")))
    md = [f"# RAVEN regression report\n\nGenerated by `scripts/raven_flow.py regression` on {stamp}.\n",
          f"Simulators: {tools}\n",
          f"**Overall: {'PASS' if ok else 'FAIL'}** ({sum(r[2] for r in rows)}/{len(rows)} checks passed, "
          f"{time.time() - t0:.0f} s)\n",
          "| Level | Test | Result | Details |\n|---|---|---|---|"]
    md += [f"| {a} | {b} | {'PASS' if c else '**FAIL**'} | {d} |" for a, b, c, d in rows]
    md.append(f"\n## Functional coverage (SoC tests, counters in tb_raven_soc)\n\n"
              f"{hit}/{tot} bins hit. This is event-count coverage collected by the testbench, not "
              f"SystemVerilog covergroups (Icarus Verilog does not support them).\n\n{cov_md}\n")
    md.append("\n## Random CPU programs\n\n| Seed | Program length | Bus stall % | Retired | Cycles | Stores | Freeze cycles | Result |\n|---|---|---|---|---|---|---|---|")
    md += [f"| {r['seed']} | {r['length']} | {r['stall_pct']} | {r['retired']} | {r['cycles']} | {r['stores']} "
           f"| {r['freeze']} | {'PASS' if r['pass'] else 'FAIL'} |" for r in rres]
    (RESULTS / "regression_report.md").write_text("\n".join(md) + "\n")
    print("\n".join(md[:4 + len(rows)]))
    print(f"\n[regression] {'PASS' if ok else 'FAIL'} - report: verification/results/regression_report.md")
    return 0 if ok else 1


# ----------------------------------------------------------------------------- synthesis
# SkyWater SKY130 HD standard cells (Apache-2.0): generated liberty as shipped by
# OpenROAD-flow-scripts, pinned to a commit for reproducibility
LIB_URL = ("https://raw.githubusercontent.com/The-OpenROAD-Project/OpenROAD-flow-scripts/"
           "7241f5ae59d5ab6aae64268dbe8ae02c8199ad9a/flow/platforms/sky130hd/lib/"
           "sky130_fd_sc_hd__tt_025C_1v80.lib")


def liberty() -> Path:
    lib = Path(os.environ.get("SKY130_LIB", BUILD / "pdk" / "sky130_fd_sc_hd__tt_025C_1v80.lib"))
    if not lib.exists():
        lib.parent.mkdir(parents=True, exist_ok=True)
        print(f"[synth] downloading SKY130 HD liberty (Apache-2.0) -> {lib}")
        import urllib.request
        urllib.request.urlretrieve(LIB_URL, lib)
    if " " in str(lib.resolve()):
        # ABC writes the absolute library path into helper files and breaks on
        # spaces: keep a cached copy in a space-free directory.
        cache = Path(os.environ.get("ProgramData", "/tmp")) / "raven_pdk"
        if " " not in str(cache):
            cache.mkdir(parents=True, exist_ok=True)
            dst = cache / lib.name
            if not dst.exists() or dst.stat().st_size != lib.stat().st_size:
                shutil.copy(lib, dst)
            return dst
    return lib


def short_path(p: Path) -> Path:
    """Windows 8.3 short path (no spaces) - ABC breaks on paths with spaces."""
    if os.name != "nt" or " " not in str(p):
        return p
    import ctypes
    buf = ctypes.create_unicode_buffer(1024)
    n = ctypes.windll.kernel32.GetShortPathNameW(str(p), buf, 1024)
    return Path(buf.value) if n else p


def cmd_synth(args) -> int:
    need("yosys")
    lib = liberty()
    variant = args.variant
    acc_w = {"final": 20, "baseline": 32}[variant]
    outdir = ROOT / "synthesis" / "reports" / variant
    outdir.mkdir(parents=True, exist_ok=True)
    netdir = BUILD / "synth" / variant
    netdir.mkdir(parents=True, exist_ok=True)
    # Paths are passed relative to the repository root and Yosys runs from
    # there, because ABC cannot handle paths containing spaces (it writes the
    # absolute genlib path into its supergate file). On Windows the 8.3 short
    # form of the root is used for the same reason.
    rel = lambda p: os.path.relpath(p, ROOT).replace("\\", "/")
    for stale in lib.parent.glob("*.super"):
        stale.unlink()
    env = dict(os.environ, RAVEN_ROOT=".", RAVEN_LIB=rel(lib), RAVEN_ACC_W=str(acc_w),
               RAVEN_OUT=rel(outdir), RAVEN_NETLIST=rel(netdir / "raven_soc_top.v"),
               RAVEN_CLK_PS=str(args.clock_ps))
    t0 = time.time()
    script = "synthesis/scripts/synth_hier.tcl" if getattr(args, "hier", False) else "synthesis/scripts/synth.tcl"
    r = run(["yosys", "-c", script], log=outdir / ("yosys_hier.log" if getattr(args, "hier", False) else "yosys.log"),
            check=False, env=env, cwd=short_path(ROOT))
    ok = r.returncode == 0
    print(f"[synth] {variant}: {'OK' if ok else 'FAILED'} in {time.time() - t0:.0f}s "
          f"(reports: {outdir.relative_to(ROOT)})")
    if not ok:
        print((r.stdout + r.stderr)[-2000:])
    return 0 if ok else 1


def parse_synth(variant: str) -> dict:
    d = ROOT / "synthesis" / "reports" / variant
    res: dict = {"variant": variant}
    if not (d / "area_stat.txt").exists():
        return res
    st = (d / "area_stat.txt").read_text()
    m = re.search(r"Chip area for (?:top )?module '\\?raven_soc_top': ([\d.]+)", st)
    res["area_um2"] = float(m.group(1)) if m else None
    cells = {}
    for line in st.splitlines():
        mm = re.match(r"^\s+(\d+)\s+(?:[\d.Ee+-]+\s+)?(sky130_fd_sc_hd__\w+)\s*$", line)
        if mm:
            cells[mm.group(2)] = cells.get(mm.group(2), 0) + int(mm.group(1))
    res["cells"] = sum(v for k, v in cells.items() if "conb" not in k)
    res["flops"] = sum(v for k, v in cells.items() if re.search(r"__(df|edf|sdf|dl)", k))
    res["cell_types"] = cells
    t = (d / "abc_timing.txt").read_text() if (d / "abc_timing.txt").exists() else ""
    m = re.findall(r"Delay =\s*([\d.]+) ps", t)
    res["abc_delay_ps"] = float(m[-1]) if m else None
    return res


def area_breakdown() -> dict:
    """Per-block area from the hierarchical run (local area x instance count)."""
    f = ROOT / "synthesis" / "reports" / "final" / "area_hierarchical.txt"
    if not f.exists():
        return {}
    local = {}
    for line in f.read_text().splitlines():
        m = re.match(r"\s*Chip area for module '(.+)': ([\d.]+)\s*$", line)   # excludes 'top module' total
        if m:
            name = m.group(1).lstrip("\\")
            name = name.split("\\")[1] if name.startswith("$paramod") else name.split("\\")[0]
            local[name] = float(m.group(2))
    g = lambda *names: sum(local.get(n, 0.0) for n in names)
    dim = 8                                         # 8x8 array, 8 post-processing lanes
    pe = g("processing_element", "mac_unit")
    blocks = {
        "Instruction memory (2 KiB flops)": g("instruction_memory"),
        "Data memory (1 KiB flops)": g("data_memory"),
        "Accelerator: systolic array (64 PEs)": dim * dim * pe,
        "Accelerator: buffers (A, B+bias, result)": g("activation_buffer", "weight_buffer", "result_buffer"),
        "Accelerator: post-processing (8 lanes)": dim * g("activation_unit", "quantization_unit")
                                                  + g("ai_accelerator"),
        "Accelerator: controller + CSRs": g("accelerator_controller", "register_interface"),
        "CPU: register file": g("register_file"),
        "CPU: pipeline, ALU, CSRs, control": g("riscv_core", "alu", "csr_unit", "if_id_reg", "id_ex_reg",
                                               "ex_mem_reg", "mem_wb_reg", "forwarding_unit",
                                               "hazard_unit", "instruction_decoder", "control_unit"),
        "Bus, INTC, system regs, reset": g("memory_bus", "interrupt_controller", "sys_regs",
                                           "reset_controller", "raven_soc_top"),
    }
    blocks["__total__"] = sum(blocks.values())
    return blocks


def cmd_ppa(_args) -> int:
    base, fin = parse_synth("baseline"), parse_synth("final")
    if "area_um2" not in base or "area_um2" not in fin:
        sys.exit("ERROR: run 'synth --variant baseline' and 'synth --variant final' first")

    def pct(a, b):
        return f"{(b - a) / a * 100:+.1f}%" if a and b else "n/a"

    out = ROOT / "results" / "area"
    out.mkdir(parents=True, exist_ok=True)
    md = ["# Baseline vs optimised synthesis (Yosys + ABC, SKY130 HD tt_025C_1v80)\n",
          "Optimisation: systolic-array accumulator width reduced from 32 to 20 bits "
          "(proven overflow-free for K <= 8: |sum| <= 8*128*128 = 131072 < 2^19). "
          "Results are sign-extended to 32 bits before bias/ReLU/requantisation, so the "
          "architectural behaviour is unchanged (same regression passes for ACC_W=20).\n",
          "| Metric | Baseline (ACC_W=32) | Optimised (ACC_W=20) | Change |", "|---|---|---|---|",
          f"| Standard-cell area (um^2) | {base['area_um2']:.0f} | {fin['area_um2']:.0f} | {pct(base['area_um2'], fin['area_um2'])} |",
          f"| Standard cells (excl. tie cells) | {base['cells']} | {fin['cells']} | {pct(base['cells'], fin['cells'])} |",
          f"| Flip-flops / latches | {base['flops']} | {fin['flops']} | {pct(base['flops'], fin['flops'])} |",
          f"| ABC critical path estimate (ps) | {base['abc_delay_ps']} | {fin['abc_delay_ps']} | {pct(base['abc_delay_ps'], fin['abc_delay_ps'])} |"]
    (out / "ppa_comparison.md").write_text("\n".join(md) + "\n")
    import json
    bd = area_breakdown()
    if bd:
        lines = ["\n## Area by block (hierarchical synthesis, optimised design)\n",
                 "From `synthesis/reports/final/area_hierarchical.txt` (`synth --hier`): local module "
                 "area x instance count. Hierarchical synthesis prevents cross-boundary optimisation, "
                 f"so its total ({bd['__total__']:.0f} um^2) is slightly above the flat netlist.\n",
                 "| Block | Area (um^2) | Share |", "|---|---|---|"]
        for k, v in bd.items():
            if k != "__total__":
                lines.append(f"| {k} | {v:.0f} | {v / bd['__total__'] * 100:.1f}% |")
        with open(out / "ppa_comparison.md", "a") as f:
            f.write("\n".join(lines) + "\n")
        md += lines
    (out / "ppa_comparison.json").write_text(json.dumps({"baseline": base, "final": fin,
                                                         "area_breakdown": bd}, indent=1))
    print("\n".join(md))
    return 0


def cmd_gls(args) -> int:
    """Gate-level simulation of the synthesised netlist (liberty-derived cell models)."""
    net = BUILD / "synth" / "final" / "raven_soc_top.v"
    if not net.exists():
        sys.exit("ERROR: run 'synth --variant final' first")
    cells = BUILD / "gls" / "sky130_cells_from_liberty.v"
    cells.parent.mkdir(parents=True, exist_ok=True)
    run(["yosys", "-q", "-p", f"read_liberty -ignore_miss_func {os.path.relpath(liberty(), ROOT)}; "
         f"write_verilog -noattr {os.path.relpath(cells, ROOT)}"], cwd=ROOT)
    img = BUILD / "gls" / "tb_gls.vvp"
    iverilog("tb_gls", [str(cells), str(net), str(ROOT / "verification/testbench/tb_gls.sv")], img)
    sw = build_all_sw()
    logs = RESULTS / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    ok, lines = True, []
    for t in args.tests:
        t0 = time.time()
        out = vvp(img, [f"+name={t}", f"+imem={sw[t] / (t + '.imem.hex')}",
                        f"+dmem={sw[t] / (t + '.dmem.hex')}", "+timeout=400000"], logs / f"gls_{t}.log")
        m = re.search(r"GLS RESULT (\S+) (PASS|FAIL) cycles=(\d+)", out)
        passed = bool(m and m.group(2) == "PASS")
        ok &= passed
        lines.append(f"| {t} | {'PASS' if passed else 'FAIL'} | {m.group(3) if m else '-'} | {time.time() - t0:.0f} s |")
        print(f"[gls] {t}: {'PASS' if passed else 'FAIL'}")
    md = ["# Gate-level simulation (post-synthesis netlist)\n",
          "Netlist: `build/synth/final/raven_soc_top.v` (Yosys, SKY130 HD). Cell models are generated "
          "from the same liberty file with `read_liberty` (functional, zero-delay, no SDF). The "
          "testbench drives only the chip pins (program-load port, fetch_en) and checks "
          "`test_done_o`/`test_pass_o`.\n",
          "| Program | Result | Cycles | Wall time |", "|---|---|---|---|", *lines]
    (RESULTS / "gls_report.md").write_text("\n".join(md) + "\n")
    return 0 if ok else 1


def cmd_reports(_args) -> int:
    """Collect key summaries into results/ (no numbers are generated here, only copied)."""
    res = ROOT / "results"
    for sub in ("simulation", "synthesis", "timing", "power", "area"):
        (res / sub).mkdir(parents=True, exist_ok=True)
    copies = [
        (RESULTS / "regression_report.md", res / "simulation" / "regression_report.md"),
        (RESULTS / "mlp_demo_report.md", res / "simulation" / "mlp_demo_report.md"),
        (RESULTS / "gls_report.md", res / "simulation" / "gls_report.md"),
        (ROOT / "synthesis/reports/final/area_stat.txt", res / "synthesis" / "area_stat_final.txt"),
        (ROOT / "synthesis/reports/baseline/area_stat.txt", res / "synthesis" / "area_stat_baseline.txt"),
        (ROOT / "physical_design/reports/pd_summary.md", res / "timing" / "pd_summary.md"),
    ]
    for src, dst in copies:
        if src.exists():
            shutil.copy(src, dst)
            print(f"[reports] {src.relative_to(ROOT)} -> {dst.relative_to(ROOT)}")
    for v in ("final", "baseline"):
        t = ROOT / "synthesis" / "reports" / v / "abc_timing.txt"
        if t.exists():
            lines = [l for l in t.read_text().splitlines() if "Delay =" in l or "Start-point" in l
                     or "End-point" in l or re.match(r"ABC: Path\s+\d+", l)]
            (res / "timing" / f"abc_critical_path_{v}.txt").write_text("\n".join(lines) + "\n")
    orfs = ROOT / "physical_design" / "reports" / "orfs_reports"
    for pat, sub in (("6_finish.rpt", "timing"), ("6_report.json", "timing")):
        for f in orfs.glob(pat):
            shutil.copy(f, res / sub / f.name)
    fin = orfs / "6_finish.rpt"
    if fin.exists():                       # power table as reported by OpenROAD
        lines = fin.read_text().splitlines()
        idx = [i for i, l in enumerate(lines) if l.startswith("Group") and "Internal" in l]
        if idx:
            i = idx[0]
            (res / "power" / "openroad_power.txt").write_text(
                "OpenROAD report_power (post-route, vectorless default activity), from "
                "physical_design/reports/orfs_reports/6_finish.rpt\n\n" + "\n".join(lines[i - 1:i + 10]) + "\n")
    pdj = ROOT / "physical_design" / "reports" / "pd_summary.json"
    if pdj.exists():
        import json
        m = json.loads(pdj.read_text())
        keys = ["finish__design__instance__area__stdcell", "finish__design__instance__utilization",
                "finish__design__instance__count__stdcell"]
        (res / "area" / "pd_area.md").write_text(
            "# Post-route area (ORFS metrics)\n\n| Metric | Value |\n|---|---|\n" +
            "".join(f"| `{k}` | {m.get(k)} |\n" for k in keys))
    return 0


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("lint")
    s = sub.add_parser("sim")
    s.add_argument("--vcd", action="store_true", help="dump waveforms to build/sim/*.vcd")
    r = sub.add_parser("regression")
    r.add_argument("--seeds", type=int, default=50)
    y = sub.add_parser("synth")
    y.add_argument("--variant", choices=["final", "baseline"], default="final")
    y.add_argument("--clock-ps", type=int, default=25000)
    y.add_argument("--hier", action="store_true", help="hierarchical run for the per-block area breakdown")
    sub.add_parser("ppa")
    g = sub.add_parser("gls")
    g.add_argument("--tests", nargs="+", default=["alu_test", "hazard_test", "irq_test", "accel_quick_test"])
    sub.add_parser("reports")
    args = ap.parse_args()
    fn = {"lint": cmd_lint, "sim": cmd_sim, "regression": cmd_regression, "synth": cmd_synth,
          "ppa": cmd_ppa, "gls": cmd_gls, "reports": cmd_reports}[args.cmd]
    sys.exit(fn(args))


if __name__ == "__main__":
    main()
