// =============================================================================
// RAVEN SoC - Instruction Decoder
// Extracts register specifiers and generates the sign-extended immediate for
// all RV32I instruction formats (I, S, B, U, J). Control signals are produced
// by control_unit, which is instantiated here so the ID stage sees a single
// decode block.
// =============================================================================
module instruction_decoder
(
  input  logic [31:0] instr,
  output logic [4:0]  rs1,
  output logic [4:0]  rs2,
  output logic [4:0]  rd,
  output logic [2:0]  funct3,
  output logic [31:0] imm,
  // control
  output logic        reg_write,
  output logic [1:0]  alu_src_a,
  output logic        alu_src_b,
  output logic [3:0]  alu_op,
  output logic        mem_read,
  output logic        mem_write,
  output logic        branch,
  output logic        jal,
  output logic        jalr,
  output logic [1:0]  wb_sel,
  output logic [1:0]  csr_op,
  output logic        csr_imm,
  output logic        is_mret,
  output logic        is_ecall,
  output logic        is_ebreak,
  output logic        uses_rs1,
  output logic        uses_rs2,
  output logic        illegal
);

  logic [6:0] opcode;
  assign opcode = instr[6:0];
  assign rs1    = instr[19:15];
  assign rs2    = instr[24:20];
  assign rd     = instr[11:7];
  assign funct3 = instr[14:12];

  // Immediate generation
  always_comb begin
    case (opcode)
      raven_pkg::OP_LUI, raven_pkg::OP_AUIPC: imm = {instr[31:12], 12'd0};                                       // U
      raven_pkg::OP_JAL:           imm = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0}; // J
      raven_pkg::OP_BRANCH:        imm = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};   // B
      raven_pkg::OP_STORE:         imm = {{21{instr[31]}}, instr[30:25], instr[11:7]};                   // S
      default:          imm = {{21{instr[31]}}, instr[30:20]};                                // I
    endcase
  end

  control_unit u_ctrl (
    .instr     (instr),
    .reg_write (reg_write),
    .alu_src_a (alu_src_a),
    .alu_src_b (alu_src_b),
    .alu_op    (alu_op),
    .mem_read  (mem_read),
    .mem_write (mem_write),
    .branch    (branch),
    .jal       (jal),
    .jalr      (jalr),
    .wb_sel    (wb_sel),
    .csr_op    (csr_op),
    .csr_imm   (csr_imm),
    .is_mret   (is_mret),
    .is_ecall  (is_ecall),
    .is_ebreak (is_ebreak),
    .uses_rs1  (uses_rs1),
    .uses_rs2  (uses_rs2),
    .illegal   (illegal)
  );

endmodule
