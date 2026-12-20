# =============================================================================
# RAVEN SoC - OpenROAD-flow-scripts (ORFS) design configuration, SKY130 HD
#
# Usage (inside an ORFS environment, e.g. docker image openroad/orfs):
#   export RAVEN_ROOT=/path/to/RAVEN-RISC-V-AI-ML-SoC
#   make -C $FLOW_HOME DESIGN_CONFIG=$RAVEN_ROOT/physical_design/config/config.mk
# or simply: scripts/run_physical_design.sh
# =============================================================================
export DESIGN_NICKNAME = raven
export DESIGN_NAME     = raven_soc_top
export PLATFORM        = sky130hd

# RTL in compile order (package first) taken from the single source of truth
export VERILOG_FILES = $(foreach f,$(shell cat $(RAVEN_ROOT)/rtl/rtl_files.f),$(RAVEN_ROOT)/$(f))
export SDC_FILE      = $(RAVEN_ROOT)/physical_design/constraints/raven.sdc

# ---------------------------------------------------------------- synthesis
# IMEM (512x32 = 16 Kbit) and DMEM (256x32 = 8 Kbit) are intentionally built
# from flip-flops (no SRAM macros, see docs/architecture.md D2); ORFS refuses
# memories above 4 Kbit in flops unless the limit is raised explicitly.
export SYNTH_MEMORY_MAX_BITS = 16384

# ---------------------------------------------------------------- floorplan
# ~70% of the standard-cell area is flip-flop based memory (IMEM 2 KiB,
# DMEM 1 KiB) plus 64 INT8 MAC PEs; a moderate utilisation keeps global
# routing congestion manageable on the 5-metal SKY130 stack.
export CORE_UTILIZATION       = 40
export PLACE_DENSITY_LB_ADDON = 0.20
export CORE_ASPECT_RATIO      = 1

# ---------------------------------------------------------------- optimisation
export TNS_END_PERCENT = 100
export SKIP_LAST_GASP  = 1
