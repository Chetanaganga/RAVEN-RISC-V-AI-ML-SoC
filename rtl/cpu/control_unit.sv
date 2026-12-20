// =============================================================================
// RAVEN SoC - Main Control Unit
// Generates datapath control signals from the instruction and flags illegal
// encodings. Supports RV32I base ISA + Zicsr + MRET/ECALL/EBREAK/WFI(no-op)
// and FENCE/FENCE.I (executed as no-ops - single in-order hart, no caches).
// =============================================================================
module control_unit
(
  input  logic [31:0] instr,
  output logic        reg_write,
  output logic [1:0]  alu_src_a,   // SRCA_*
  output logic        alu_src_b,   // 0: rs2, 1: immediate
  output logic [3:0]  alu_op,
  output logic        mem_read,
  output logic        mem_write,
  output logic        branch,
  output logic        jal,
  output logic        jalr,
  output logic [1:0]  wb_sel,      // WB_*
  output logic [1:0]  csr_op,      // CSR_*
  output logic        csr_imm,     // CSR uses zimm (rs1 field) instead of rs1 value
  output logic        is_mret,
  output logic        is_ecall,
  output logic        is_ebreak,
  output logic        uses_rs1,
  output logic        uses_rs2,
  output logic        illegal
);

  logic [6:0] opcode;
  logic [2:0] funct3;
  logic [6:0] funct7;

  assign opcode = instr[6:0];
  assign funct3 = instr[14:12];
  assign funct7 = instr[31:25];

  always_comb begin
    // safe defaults = no side effects
    reg_write = 1'b0;
    alu_src_a = raven_pkg::SRCA_RS1;
    alu_src_b = 1'b0;
    alu_op    = raven_pkg::ALU_ADD;
    mem_read  = 1'b0;
    mem_write = 1'b0;
    branch    = 1'b0;
    jal       = 1'b0;
    jalr      = 1'b0;
    wb_sel    = raven_pkg::WB_ALU;
    csr_op    = raven_pkg::CSR_NONE;
    csr_imm   = 1'b0;
    is_mret   = 1'b0;
    is_ecall  = 1'b0;
    is_ebreak = 1'b0;
    uses_rs1  = 1'b0;
    uses_rs2  = 1'b0;
    illegal   = 1'b0;

    if (instr[1:0] != 2'b11) begin
      illegal = 1'b1;                       // compressed / invalid encodings
    end else begin
      case (opcode)
        raven_pkg::OP_LUI: begin
          reg_write = 1'b1; alu_src_a = raven_pkg::SRCA_ZERO; alu_src_b = 1'b1;
        end
        raven_pkg::OP_AUIPC: begin
          reg_write = 1'b1; alu_src_a = raven_pkg::SRCA_PC; alu_src_b = 1'b1;
        end
        raven_pkg::OP_JAL: begin
          reg_write = 1'b1; jal = 1'b1; wb_sel = raven_pkg::WB_PC4;
        end
        raven_pkg::OP_JALR: begin
          reg_write = 1'b1; jalr = 1'b1; wb_sel = raven_pkg::WB_PC4; uses_rs1 = 1'b1;
          alu_src_b = 1'b1;
          illegal   = (funct3 != 3'b000);
        end
        raven_pkg::OP_BRANCH: begin
          branch = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
          illegal = (funct3 == 3'b010) || (funct3 == 3'b011);
        end
        raven_pkg::OP_LOAD: begin
          reg_write = 1'b1; mem_read = 1'b1; wb_sel = raven_pkg::WB_MEM; alu_src_b = 1'b1;
          uses_rs1  = 1'b1;
          illegal   = (funct3 == 3'b011) || (funct3 == 3'b110) || (funct3 == 3'b111);
        end
        raven_pkg::OP_STORE: begin
          mem_write = 1'b1; alu_src_b = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
          illegal   = (funct3 > 3'b010);
        end
        raven_pkg::OP_IMM: begin
          reg_write = 1'b1; alu_src_b = 1'b1; uses_rs1 = 1'b1;
          case (funct3)
            3'b000: alu_op = raven_pkg::ALU_ADD;
            3'b010: alu_op = raven_pkg::ALU_SLT;
            3'b011: alu_op = raven_pkg::ALU_SLTU;
            3'b100: alu_op = raven_pkg::ALU_XOR;
            3'b110: alu_op = raven_pkg::ALU_OR;
            3'b111: alu_op = raven_pkg::ALU_AND;
            3'b001: begin
              alu_op  = raven_pkg::ALU_SLL;
              illegal = (funct7 != 7'b0000000);
            end
            3'b101: begin
              alu_op  = funct7[5] ? raven_pkg::ALU_SRA : raven_pkg::ALU_SRL;
              illegal = (funct7 != 7'b0000000) && (funct7 != 7'b0100000);
            end
            default: ;
          endcase
        end
        raven_pkg::OP_REG: begin
          reg_write = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
          illegal   = (funct7 != 7'b0000000) && (funct7 != 7'b0100000);
          if (funct7 == 7'b0100000 && funct3 != 3'b000 && funct3 != 3'b101)
            illegal = 1'b1;
          case (funct3)
            3'b000: alu_op = funct7[5] ? raven_pkg::ALU_SUB : raven_pkg::ALU_ADD;
            3'b001: alu_op = raven_pkg::ALU_SLL;
            3'b010: alu_op = raven_pkg::ALU_SLT;
            3'b011: alu_op = raven_pkg::ALU_SLTU;
            3'b100: alu_op = raven_pkg::ALU_XOR;
            3'b101: alu_op = funct7[5] ? raven_pkg::ALU_SRA : raven_pkg::ALU_SRL;
            3'b110: alu_op = raven_pkg::ALU_OR;
            3'b111: alu_op = raven_pkg::ALU_AND;
            default: ;
          endcase
        end
        raven_pkg::OP_FENCE: begin
          // FENCE / FENCE.I: architectural no-op for this in-order hart
          illegal = (funct3 != 3'b000) && (funct3 != 3'b001);
        end
        raven_pkg::OP_SYSTEM: begin
          if (funct3 == 3'b000) begin
            case (instr[31:7])
              25'h0000000: is_ecall  = 1'b1;                        // ECALL
              25'h0002000: is_ebreak = 1'b1;                        // EBREAK
              25'h0604000: is_mret   = 1'b1;                        // MRET
              25'h020A000: ;                                        // WFI -> no-op
              default:     illegal   = 1'b1;
            endcase
          end else if (funct3 == 3'b100) begin
            illegal = 1'b1;
          end else begin
            reg_write = 1'b1;
            wb_sel    = raven_pkg::WB_CSR;
            csr_imm   = funct3[2];
            uses_rs1  = ~funct3[2];
            case (funct3[1:0])
              2'b01:   csr_op = raven_pkg::CSR_RW;
              2'b10:   csr_op = raven_pkg::CSR_RS;
              2'b11:   csr_op = raven_pkg::CSR_RC;
              default: csr_op = raven_pkg::CSR_NONE;
            endcase
          end
        end
        default: illegal = 1'b1;
      endcase
    end

    // an illegal instruction must never cause architectural side effects
    if (illegal) begin
      reg_write = 1'b0; mem_read = 1'b0; mem_write = 1'b0;
      branch = 1'b0; jal = 1'b0; jalr = 1'b0; csr_op = raven_pkg::CSR_NONE;
      is_mret = 1'b0; is_ecall = 1'b0; is_ebreak = 1'b0;
    end
  end

endmodule
