# Gate-level simulation (post-synthesis netlist)

Netlist: `build/synth/final/raven_soc_top.v` (Yosys, SKY130 HD). Cell models are generated from the same liberty file with `read_liberty` (functional, zero-delay, no SDF). The testbench drives only the chip pins (program-load port, fetch_en) and checks `test_done_o`/`test_pass_o`.

| Program | Result | Cycles | Wall time |
|---|---|---|---|
| alu_test | PASS | 146 | 104 s |
| hazard_test | PASS | 151 | 104 s |
| irq_test | PASS | 833 | 177 s |
| accel_quick_test | PASS | 1501 | 277 s |
