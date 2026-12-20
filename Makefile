# =============================================================================
# RAVEN SoC - top-level Makefile
#   make lint    Verilator -Wall lint of the full RTL
#   make sim     quick smoke simulation (unit, accelerator, CPU random, SoC demo)
#   make test    full regression -> verification/results/regression_report.md
#   make synth   Yosys synthesis to SKY130 HD (optimised design)
#   make ppa     baseline vs optimised synthesis + PPA comparison report
#   make pnr     RTL-to-GDSII with OpenROAD-flow-scripts (docker or ORFS env)
#   make reports regenerate the consolidated results/ summaries
#   make all     lint + test + synth + ppa + pnr
# =============================================================================
PYTHON ?= python3
FLOW   := $(PYTHON) scripts/raven_flow.py

.PHONY: all lint sim test synth ppa pnr reports clean

all: lint test synth ppa pnr

lint:
	$(FLOW) lint

sim:
	$(FLOW) sim

test:
	$(FLOW) regression --seeds 50

synth:
	$(FLOW) synth --variant final

ppa:
	$(FLOW) synth --variant baseline
	$(FLOW) ppa

pnr:
	bash scripts/run_physical_design.sh

reports:
	$(FLOW) reports

clean:
	rm -rf build
