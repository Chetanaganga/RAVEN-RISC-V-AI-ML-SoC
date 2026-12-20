# =============================================================================
# RAVEN SoC - hierarchical synthesis for a per-block AREA breakdown only.
# Same front end / library as synth.tcl but without flattening, so that
# `stat -liberty` reports the mapped area of every module. Cross-boundary
# optimisation is lost, so the total is slightly larger than the flat netlist;
# use synth.tcl results for the design totals.
# Environment: RAVEN_ROOT, RAVEN_LIB, RAVEN_ACC_W, RAVEN_OUT
# =============================================================================
yosys -import
set root  $::env(RAVEN_ROOT)
set lib   $::env(RAVEN_LIB)
set acc_w $::env(RAVEN_ACC_W)
set out   $::env(RAVEN_OUT)

read_liberty -lib $lib
set fl [open "$root/rtl/rtl_files.f" r]
foreach f [split [read $fl] "\n"] {
  set f [string trim $f]
  if {$f ne ""} { read_verilog -sv "$root/$f" }
}
close $fl
chparam -set ACC_W $acc_w raven_soc_top
hierarchy -check -top raven_soc_top
synth -top raven_soc_top
dfflibmap -liberty $lib
abc -liberty $lib
opt_clean -purge
tee -q -o "$out/area_hierarchical.txt" stat -liberty $lib -top raven_soc_top
