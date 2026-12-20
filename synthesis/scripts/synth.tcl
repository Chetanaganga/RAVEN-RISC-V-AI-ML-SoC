# =============================================================================
# RAVEN SoC - Yosys logic synthesis to SkyWater SKY130 HD standard cells
#
# Invoked by scripts/raven_flow.py synth  (yosys -c synthesis/scripts/synth.tcl)
# Environment:
#   RAVEN_ROOT     repository root
#   RAVEN_LIB      sky130_fd_sc_hd__tt_025C_1v80.lib (typical corner, 25C, 1.80 V)
#   RAVEN_ACC_W    systolic accumulator width (20 = optimised, 32 = baseline)
#   RAVEN_CLK_PS   ABC delay target in ps
#   RAVEN_OUT      report directory
#   RAVEN_NETLIST  gate-level netlist output path
# Timing reported here is ABC's pre-placement estimate (no wires, no clock
# tree). Sign-off style STA is done by OpenROAD in the physical-design flow.
# =============================================================================
yosys -import

set root    $::env(RAVEN_ROOT)
set lib     $::env(RAVEN_LIB)
set acc_w   $::env(RAVEN_ACC_W)
set clk_ps  $::env(RAVEN_CLK_PS)
set out     $::env(RAVEN_OUT)
set netlist $::env(RAVEN_NETLIST)

# ---------------------------------------------------------------- read / elaborate
# standard cells as blackboxes: gives 'check' the cell port directions
read_liberty -lib $lib
set fl [open "$root/rtl/rtl_files.f" r]
foreach f [split [read $fl] "\n"] {
  set f [string trim $f]
  if {$f ne ""} { read_verilog -sv "$root/$f" }
}
close $fl

chparam -set ACC_W $acc_w raven_soc_top
hierarchy -check -top raven_soc_top

# hierarchical statistics before flattening (per-block cell usage)
synth -top raven_soc_top -run :fine
tee -q -o "$out/hierarchy_generic_stat.txt" stat

# ---------------------------------------------------------------- generic synthesis
synth -top raven_soc_top -flatten
tee -q -o "$out/check_generic.txt" check

# ---------------------------------------------------------------- technology mapping
dfflibmap -liberty $lib

# inline an ABC script file ("+cmd1;cmd2", spaces -> commas) so paths with spaces work
proc abc_inline {path} {
  set cmds {}
  set fa [open $path r]
  foreach line [split [read $fa] "\n"] {
    set line [string trim $line]
    if {$line ne "" && [string index $line 0] ne "#"} { lappend cmds [string map {" " ","} $line] }
  }
  close $fa
  return "+[join $cmds {;}]"
}

# delay-driven mapping + buffering/sizing; the ABC log (incl. stime -p) is
# kept as the pre-placement timing report
tee -q -o "$out/abc_timing.txt" abc -liberty $lib -D $clk_ps -script [abc_inline "$root/synthesis/scripts/abc_map.script"]
setundef -zero
hilomap -singleton -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
splitnets
opt_clean -purge

# ---------------------------------------------------------------- reports
tee -q -o "$out/check.txt" check -assert
tee -q -o "$out/area_stat.txt" stat -liberty $lib

write_verilog -noattr -noexpr -nohex -nodec $netlist
puts "RAVEN synthesis complete: ACC_W=$acc_w netlist=$netlist"
