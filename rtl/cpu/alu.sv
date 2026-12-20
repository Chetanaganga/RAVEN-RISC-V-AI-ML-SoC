// =============================================================================
// RAVEN SoC - RV32I Arithmetic Logic Unit
// Purely combinational. Shift amounts use operand_b[4:0] as per RV32I.
// =============================================================================
module alu
(
  input  logic [3:0]  alu_op,
  input  logic [31:0] operand_a,
  input  logic [31:0] operand_b,
  output logic [31:0] result
);

  logic [4:0] shamt;
  assign shamt = operand_b[4:0];

  always_comb begin
    case (alu_op)
      raven_pkg::ALU_ADD : result = operand_a + operand_b;
      raven_pkg::ALU_SUB : result = operand_a - operand_b;
      raven_pkg::ALU_SLL : result = operand_a << shamt;
      raven_pkg::ALU_SLT : result = {31'd0, $signed(operand_a) < $signed(operand_b)};
      raven_pkg::ALU_SLTU: result = {31'd0, operand_a < operand_b};
      raven_pkg::ALU_XOR : result = operand_a ^ operand_b;
      raven_pkg::ALU_SRL : result = operand_a >> shamt;
      raven_pkg::ALU_SRA : result = $unsigned($signed(operand_a) >>> shamt);
      raven_pkg::ALU_OR  : result = operand_a | operand_b;
      raven_pkg::ALU_AND : result = operand_a & operand_b;
      default : result = 32'd0;
    endcase
  end

endmodule
