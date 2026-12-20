# Contributing to RAVEN

Thanks for your interest! This project values **verified, reproducible
results** over volume.

## Ground rules

1. **Every RTL change must keep the regression green**: `make lint test`.
   Add or extend a test that fails without your change.
2. **Never commit fabricated results.** Reports, logs, waveforms and layout
   images must be produced by the scripts in this repository (`make test`,
   `make synth ppa`, `make pnr`, `scripts/make_figures.py`).
3. **Synthesisable RTL only** in `rtl/`: no `initial` blocks, delays,
   `$display` or other simulation-only constructs. Lint must stay at 0
   warnings; new waivers in `rtl/lint_waivers.vlt` need a comment.
4. **Keep the file list current**: new RTL files go into `rtl/rtl_files.f`
   (in dependency order) – it is the single source of truth for simulation,
   lint, synthesis and physical design.
5. **No proprietary content**: do not add PDK files, liberty/LEF files,
   licensed IP or confidential data. Open PDK data is downloaded on demand.

## Coding style

* SystemVerilog-2012, `logic`, `always_ff` / `always_comb`, active-low async reset `rst_n`.
* One module per file (exception: `pipeline_registers.sv`), file name = module name.
* Package constants are referenced as `raven_pkg::NAME` (portable to Yosys' native frontend).
* Python: standard library + NumPy only for the reference models.

## Workflow

```bash
git checkout -b feature/my-change
make lint test            # must pass
make synth ppa            # if the change affects area/timing
git commit -s -m "Describe the change"
```

Open a pull request describing what changed, how it was verified and any
effect on the PPA numbers.
