// =============================================================================
// RAVEN SoC - Hazard Detection Unit
// Detects the only RAW hazard that forwarding cannot resolve: a consumer in
// ID that depends on a load or CSR read currently in EX (result only becomes
// available at the end of MEM). Inserts a single bubble in that case.
// Control hazards (taken branches / jumps / traps) are handled by flushes in
// riscv_core; data-bus wait states freeze the whole pipeline (bus_stall).
// =============================================================================
module hazard_unit (
  input  logic       id_valid,
  input  logic [4:0] id_rs1,
  input  logic [4:0] id_rs2,
  input  logic       id_uses_rs1,
  input  logic       id_uses_rs2,
  input  logic       ex_valid,
  input  logic [4:0] ex_rd,
  input  logic       ex_reg_write,
  input  logic       ex_late_result,   // EX instruction is a load or CSR access
  output logic       load_use_stall
);

  logic rs1_hit, rs2_hit;
  assign rs1_hit = id_uses_rs1 && (id_rs1 == ex_rd);
  assign rs2_hit = id_uses_rs2 && (id_rs2 == ex_rd);

  assign load_use_stall = id_valid && ex_valid && ex_reg_write && ex_late_result &&
                          (ex_rd != 5'd0) && (rs1_hit || rs2_hit);

endmodule
