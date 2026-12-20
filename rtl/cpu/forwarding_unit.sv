// =============================================================================
// RAVEN SoC - Forwarding (Bypass) Unit
// Selects the most recent value of an EX-stage source operand:
//   2'b10 : forward from EX/MEM (result produced by the previous instruction)
//   2'b01 : forward from MEM/WB (result produced two instructions earlier)
//   2'b00 : use the value read from the register file in ID
// EX/MEM has priority because it holds the younger (more recent) producer.
// =============================================================================
module forwarding_unit (
  input  logic [4:0] ex_rs1,
  input  logic [4:0] ex_rs2,
  input  logic       mem_valid,
  input  logic       mem_reg_write,
  input  logic [4:0] mem_rd,
  input  logic       wb_valid,
  input  logic       wb_reg_write,
  input  logic [4:0] wb_rd,
  output logic [1:0] fwd_a,
  output logic [1:0] fwd_b
);

  logic mem_fwd_ok, wb_fwd_ok;
  assign mem_fwd_ok = mem_valid && mem_reg_write && (mem_rd != 5'd0);
  assign wb_fwd_ok  = wb_valid  && wb_reg_write  && (wb_rd  != 5'd0);

  always_comb begin
    if (mem_fwd_ok && (mem_rd == ex_rs1))     fwd_a = 2'b10;
    else if (wb_fwd_ok && (wb_rd == ex_rs1))  fwd_a = 2'b01;
    else                                      fwd_a = 2'b00;

    if (mem_fwd_ok && (mem_rd == ex_rs2))     fwd_b = 2'b10;
    else if (wb_fwd_ok && (wb_rd == ex_rs2))  fwd_b = 2'b01;
    else                                      fwd_b = 2'b00;
  end

endmodule
