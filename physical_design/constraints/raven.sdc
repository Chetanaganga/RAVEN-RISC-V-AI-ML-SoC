# =============================================================================
# RAVEN SoC - timing constraints (OpenROAD / OpenSTA)
# Single clock domain. 25 ns (40 MHz) target, chosen from the pre-layout
# Yosys/ABC critical-path estimate plus margin for wires, clock tree and
# I/O (see docs/synthesis_report.md / docs/ppa_analysis.md).
# =============================================================================
current_design raven_soc_top

set clk_name      core_clock
set clk_port_name clk
set clk_period    25.0
set clk_io_pct    0.2

set clk_port [get_ports $clk_port_name]
create_clock -name $clk_name -period $clk_period $clk_port

# virtual clock for I/O timing
set clk_io_name vclk_$clk_name
create_clock -name $clk_io_name -period $clk_period

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name $non_clock_inputs
set_output_delay [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name [all_outputs]

# rst_n is asynchronous (2-flop synchroniser in reset_controller); fetch_en is
# synchronised by a 2-flop synchroniser as well.
set_false_path -from [get_ports rst_n]
set_false_path -from [get_ports fetch_en]
