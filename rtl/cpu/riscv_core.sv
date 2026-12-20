// =============================================================================
// RAVEN SoC - RV32I 5-stage Pipelined Core ("raven_cpu")
//
//   IF -> ID -> EX -> MEM -> WB
//
// * Classic in-order pipeline, static not-taken prediction, branches/jumps
//   resolved in EX (2-cycle penalty when taken).
// * Full forwarding EX/MEM->EX and MEM/WB->EX, write-through register file
//   (WB->ID). One-cycle load-use (and CSR-use) interlock.
// * Precise traps committed in MEM: illegal instruction, ECALL, EBREAK,
//   instruction/load/store misaligned & access faults, machine external
//   interrupt. MRET also redirects from MEM.
// * Data bus: single-cycle request/grant. If the request is not granted
//   (accelerator DMA owns the data memory), the whole pipeline freezes.
// * Instruction port: combinational read of the instruction memory.
// =============================================================================
module riscv_core
#(
  parameter logic [31:0] RESET_PC = raven_pkg::IMEM_BASE
)(
  input  logic        clk,
  input  logic        rst_n,
  // instruction port
  output logic [31:0] imem_addr,
  input  logic [31:0] imem_rdata,
  input  logic        imem_err,
  // data port
  output logic        dbus_req,
  output logic        dbus_we,
  output logic [3:0]  dbus_be,
  output logic [31:0] dbus_addr,
  output logic [31:0] dbus_wdata,
  input  logic        dbus_gnt,
  input  logic [31:0] dbus_rdata,
  input  logic        dbus_err,
  // interrupt
  input  logic        ext_irq,
  // retirement trace (verification / debug; unused outputs are removed in synthesis)
  output logic        rvfi_valid,
  output logic [31:0] rvfi_pc,
  output logic [31:0] rvfi_instr,
  output logic        rvfi_rd_we,
  output logic [4:0]  rvfi_rd,
  output logic [31:0] rvfi_rd_data,
  output logic        trap_valid,
  output logic [31:0] trap_cause_o
);

  // ===========================================================================
  // Global pipeline control signals
  // ===========================================================================
  logic freeze;          // data-bus wait: hold every stage
  logic load_use;        // ID consumer waits one cycle for load/CSR in EX
  logic ex_redirect;     // taken branch / jump resolved in EX
  logic [31:0] ex_target;
  logic mem_redirect;    // trap entry or MRET in MEM
  logic [31:0] mem_target;

  // ===========================================================================
  // IF stage
  // ===========================================================================
  logic [31:0] pc_f;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)            pc_f <= RESET_PC;
    else if (mem_redirect) pc_f <= mem_target;
    else if (freeze)       pc_f <= pc_f;
    else if (ex_redirect)  pc_f <= ex_target;
    else if (load_use)     pc_f <= pc_f;
    else                   pc_f <= pc_f + 32'd4;
  end

  assign imem_addr = pc_f;

  // IF/ID ----------------------------------------------------------------------
  logic        d_valid, d_fault;
  logic [31:0] d_pc, d_instr;

  if_id_reg u_if_id (
    .clk, .rst_n,
    .hold    (freeze || (load_use && !ex_redirect && !mem_redirect)),
    .flush   (ex_redirect || mem_redirect),
    .valid_i (1'b1),
    .pc_i    (pc_f),
    .instr_i (imem_rdata),
    .fault_i (imem_err),
    .valid_o (d_valid),
    .pc_o    (d_pc),
    .instr_o (d_instr),
    .fault_o (d_fault)
  );

  // ===========================================================================
  // ID stage
  // ===========================================================================
  logic [4:0]  d_rs1, d_rs2, d_rd;
  logic [2:0]  d_funct3;
  logic [31:0] d_imm, d_rs1_val, d_rs2_val;
  logic        d_reg_write, d_alu_src_b, d_mem_read, d_mem_write, d_branch, d_jal, d_jalr;
  logic        d_csr_imm, d_is_mret, d_is_ecall, d_is_ebreak, d_uses_rs1, d_uses_rs2, d_illegal;
  logic [1:0]  d_alu_src_a, d_wb_sel, d_csr_op;
  logic [3:0]  d_alu_op;

  instruction_decoder u_dec (
    .instr     (d_instr),
    .rs1       (d_rs1),
    .rs2       (d_rs2),
    .rd        (d_rd),
    .funct3    (d_funct3),
    .imm       (d_imm),
    .reg_write (d_reg_write),
    .alu_src_a (d_alu_src_a),
    .alu_src_b (d_alu_src_b),
    .alu_op    (d_alu_op),
    .mem_read  (d_mem_read),
    .mem_write (d_mem_write),
    .branch    (d_branch),
    .jal       (d_jal),
    .jalr      (d_jalr),
    .wb_sel    (d_wb_sel),
    .csr_op    (d_csr_op),
    .csr_imm   (d_csr_imm),
    .is_mret   (d_is_mret),
    .is_ecall  (d_is_ecall),
    .is_ebreak (d_is_ebreak),
    .uses_rs1  (d_uses_rs1),
    .uses_rs2  (d_uses_rs2),
    .illegal   (d_illegal)
  );

  // write-back port (driven from WB stage)
  logic        w_valid, w_fresh, w_reg_write;
  logic [4:0]  w_rd;
  logic [31:0] w_data, w_pc, w_instr;

  register_file u_rf (
    .clk, .rst_n,
    .rs1_addr (d_rs1),
    .rs2_addr (d_rs2),
    .rs1_data (d_rs1_val),
    .rs2_data (d_rs2_val),
    .we       (w_valid && w_reg_write),
    .rd_addr  (w_rd),
    .rd_data  (w_data)
  );

  // decode-stage exceptions (priority: fetch fault > illegal > ebreak/ecall)
  logic        d_exc;
  logic [31:0] d_exc_cause, d_exc_tval;
  always_comb begin
    d_exc       = d_fault || d_illegal || d_is_ecall || d_is_ebreak;
    d_exc_cause = raven_pkg::CAUSE_ECALL_M;
    d_exc_tval  = 32'd0;
    if (d_fault) begin
      d_exc_cause = raven_pkg::CAUSE_INSTR_FAULT;   d_exc_tval = d_pc;
    end else if (d_illegal) begin
      d_exc_cause = raven_pkg::CAUSE_ILLEGAL_INSTR; d_exc_tval = d_instr;
    end else if (d_is_ebreak) begin
      d_exc_cause = raven_pkg::CAUSE_BREAKPOINT;    d_exc_tval = d_pc;
    end
  end

  // ID/EX ----------------------------------------------------------------------
  logic        e_valid, e_reg_write, e_alu_src_b, e_mem_read, e_mem_write, e_branch, e_jal, e_jalr;
  logic        e_csr_imm, e_is_mret, e_exc;
  logic [31:0] e_pc, e_instr, e_rs1_val, e_rs2_val, e_imm, e_exc_cause, e_exc_tval;
  logic [4:0]  e_rs1, e_rs2, e_rd;
  logic [2:0]  e_funct3;
  logic [1:0]  e_alu_src_a, e_wb_sel, e_csr_op;
  logic [3:0]  e_alu_op;

  id_ex_reg u_id_ex (
    .clk, .rst_n,
    .hold        (freeze),
    .flush       (load_use || ex_redirect || mem_redirect),
    .valid_i     (d_valid),
    .pc_i        (d_pc),
    .instr_i     (d_instr),
    .rs1_val_i   (d_rs1_val),
    .rs2_val_i   (d_rs2_val),
    .imm_i       (d_imm),
    .rs1_i       (d_rs1),
    .rs2_i       (d_rs2),
    .rd_i        (d_rd),
    .funct3_i    (d_funct3),
    .reg_write_i (d_reg_write && !d_exc),
    .alu_src_a_i (d_alu_src_a),
    .alu_src_b_i (d_alu_src_b),
    .alu_op_i    (d_alu_op),
    .mem_read_i  (d_mem_read  && !d_exc),
    .mem_write_i (d_mem_write && !d_exc),
    .branch_i    (d_branch    && !d_exc),
    .jal_i       (d_jal       && !d_exc),
    .jalr_i      (d_jalr      && !d_exc),
    .wb_sel_i    (d_wb_sel),
    .csr_op_i    (d_exc ? raven_pkg::CSR_NONE : d_csr_op),
    .csr_imm_i   (d_csr_imm),
    .is_mret_i   (d_is_mret && !d_exc),
    .exc_i       (d_valid && d_exc),
    .exc_cause_i (d_exc_cause),
    .exc_tval_i  (d_exc_tval),
    .valid_o     (e_valid),
    .pc_o        (e_pc),
    .instr_o     (e_instr),
    .rs1_val_o   (e_rs1_val),
    .rs2_val_o   (e_rs2_val),
    .imm_o       (e_imm),
    .rs1_o       (e_rs1),
    .rs2_o       (e_rs2),
    .rd_o        (e_rd),
    .funct3_o    (e_funct3),
    .reg_write_o (e_reg_write),
    .alu_src_a_o (e_alu_src_a),
    .alu_src_b_o (e_alu_src_b),
    .alu_op_o    (e_alu_op),
    .mem_read_o  (e_mem_read),
    .mem_write_o (e_mem_write),
    .branch_o    (e_branch),
    .jal_o       (e_jal),
    .jalr_o      (e_jalr),
    .wb_sel_o    (e_wb_sel),
    .csr_op_o    (e_csr_op),
    .csr_imm_o   (e_csr_imm),
    .is_mret_o   (e_is_mret),
    .exc_o       (e_exc),
    .exc_cause_o (e_exc_cause),
    .exc_tval_o  (e_exc_tval)
  );

  hazard_unit u_hazard (
    .id_valid       (d_valid),
    .id_rs1         (d_rs1),
    .id_rs2         (d_rs2),
    .id_uses_rs1    (d_uses_rs1),
    .id_uses_rs2    (d_uses_rs2),
    .ex_valid       (e_valid),
    .ex_rd          (e_rd),
    .ex_reg_write   (e_reg_write),
    .ex_late_result (e_mem_read || (e_csr_op != raven_pkg::CSR_NONE)),
    .load_use_stall (load_use)
  );

  // ===========================================================================
  // EX stage
  // ===========================================================================
  logic        m_valid, m_reg_write, m_mem_read, m_mem_write, m_is_mret, m_exc;
  logic [31:0] m_pc, m_instr, m_result, m_store_data, m_csr_src, m_exc_cause, m_exc_tval;
  logic [4:0]  m_rd;
  logic [2:0]  m_funct3;
  logic [1:0]  m_wb_sel, m_csr_op;

  logic [1:0]  fwd_a, fwd_b;
  logic [31:0] e_op1, e_op2, alu_a, alu_b, alu_y, e_result;

  forwarding_unit u_fwd (
    .ex_rs1        (e_rs1),
    .ex_rs2        (e_rs2),
    .mem_valid     (m_valid),
    .mem_reg_write (m_reg_write),
    .mem_rd        (m_rd),
    .wb_valid      (w_valid),
    .wb_reg_write  (w_reg_write),
    .wb_rd         (w_rd),
    .fwd_a         (fwd_a),
    .fwd_b         (fwd_b)
  );

  always_comb begin
    case (fwd_a)
      2'b10:   e_op1 = m_result;
      2'b01:   e_op1 = w_data;
      default: e_op1 = e_rs1_val;
    endcase
    case (fwd_b)
      2'b10:   e_op2 = m_result;
      2'b01:   e_op2 = w_data;
      default: e_op2 = e_rs2_val;
    endcase
  end

  always_comb begin
    case (e_alu_src_a)
      raven_pkg::SRCA_PC:   alu_a = e_pc;
      raven_pkg::SRCA_ZERO: alu_a = 32'd0;
      default:   alu_a = e_op1;
    endcase
  end
  assign alu_b = e_alu_src_b ? e_imm : e_op2;

  alu u_alu (
    .alu_op    (e_alu_op),
    .operand_a (alu_a),
    .operand_b (alu_b),
    .result    (alu_y)
  );

  // branch unit
  logic br_cond;
  always_comb begin
    case (e_funct3)
      3'b000:  br_cond = (e_op1 == e_op2);                     // BEQ
      3'b001:  br_cond = (e_op1 != e_op2);                     // BNE
      3'b100:  br_cond = ($signed(e_op1) <  $signed(e_op2));   // BLT
      3'b101:  br_cond = ($signed(e_op1) >= $signed(e_op2));   // BGE
      3'b110:  br_cond = (e_op1 <  e_op2);                     // BLTU
      3'b111:  br_cond = (e_op1 >= e_op2);                     // BGEU
      default: br_cond = 1'b0;
    endcase
  end

  logic        e_take, e_misaligned, e_exc_all;
  logic [31:0] e_exc_cause_all, e_exc_tval_all;

  assign ex_target    = e_jalr ? ((e_op1 + e_imm) & ~32'd1) : (e_pc + e_imm);
  assign e_take       = e_valid && !e_exc && (e_jal || e_jalr || (e_branch && br_cond));
  assign e_misaligned = e_take && ex_target[1];
  assign ex_redirect  = e_take && !e_misaligned;
  assign e_result     = (e_jal || e_jalr) ? (e_pc + 32'd4) : alu_y;

  assign e_exc_all       = e_exc || e_misaligned;
  assign e_exc_cause_all = e_exc ? e_exc_cause : raven_pkg::CAUSE_INSTR_MISALIGNED;
  assign e_exc_tval_all  = e_exc ? e_exc_tval  : ex_target;

  // EX/MEM ---------------------------------------------------------------------
  ex_mem_reg u_ex_mem (
    .clk, .rst_n,
    .hold         (freeze),
    .flush        (mem_redirect),
    .valid_i      (e_valid),
    .pc_i         (e_pc),
    .instr_i      (e_instr),
    .result_i     (e_result),
    .store_data_i (e_op2),
    .csr_src_i    (e_csr_imm ? {27'd0, e_rs1} : e_op1),
    .rd_i         (e_rd),
    .funct3_i     (e_funct3),
    .reg_write_i  (e_reg_write && !e_misaligned),
    .mem_read_i   (e_mem_read),
    .mem_write_i  (e_mem_write),
    .wb_sel_i     (e_wb_sel),
    .csr_op_i     (e_csr_op),
    .is_mret_i    (e_is_mret),
    .exc_i        (e_valid && e_exc_all),
    .exc_cause_i  (e_exc_cause_all),
    .exc_tval_i   (e_exc_tval_all),
    .valid_o      (m_valid),
    .pc_o         (m_pc),
    .instr_o      (m_instr),
    .result_o     (m_result),
    .store_data_o (m_store_data),
    .csr_src_o    (m_csr_src),
    .rd_o         (m_rd),
    .funct3_o     (m_funct3),
    .reg_write_o  (m_reg_write),
    .mem_read_o   (m_mem_read),
    .mem_write_o  (m_mem_write),
    .wb_sel_o     (m_wb_sel),
    .csr_op_o     (m_csr_op),
    .is_mret_o    (m_is_mret),
    .exc_o        (m_exc),
    .exc_cause_o  (m_exc_cause),
    .exc_tval_o   (m_exc_tval)
  );

  // ===========================================================================
  // MEM stage
  // ===========================================================================
  logic        m_mem_op, m_misaligned, m_csr_access, m_csr_illegal;
  logic        irq_pending, irq_take, exc_take, trap_take, mret_take;
  logic [31:0] csr_rdata, mtvec, mepc, exc_cause, exc_tval;
  logic [1:0]  m_off;

  assign m_mem_op = m_mem_read || m_mem_write;
  assign m_off    = m_result[1:0];

  always_comb begin
    case (m_funct3[1:0])
      2'b00:   m_misaligned = 1'b0;               // byte
      2'b01:   m_misaligned = m_off[0];           // half
      default: m_misaligned = (m_off != 2'b00);   // word
    endcase
  end

  // Interrupts are taken on the (valid) instruction in MEM, before it executes.
  assign irq_take = m_valid && irq_pending;

  assign dbus_req  = m_valid && m_mem_op && !m_exc && !m_misaligned && !irq_take;
  assign dbus_we   = m_mem_write;
  assign dbus_addr = {m_result[31:2], 2'b00};
  assign freeze    = dbus_req && !dbus_gnt;

  // store data alignment / byte enables
  always_comb begin
    case (m_funct3[1:0])
      2'b00: begin
        dbus_wdata = {4{m_store_data[7:0]}};
        dbus_be    = 4'b0001 << m_off;
      end
      2'b01: begin
        dbus_wdata = {2{m_store_data[15:0]}};
        dbus_be    = m_off[1] ? 4'b1100 : 4'b0011;
      end
      default: begin
        dbus_wdata = m_store_data;
        dbus_be    = 4'b1111;
      end
    endcase
  end

  // load data extraction
  logic [31:0] load_data;
  logic [7:0]  ld_byte;
  logic [15:0] ld_half;
  assign ld_byte = m_off[1] ? (m_off[0] ? dbus_rdata[31:24] : dbus_rdata[23:16])
                           : (m_off[0] ? dbus_rdata[15:8]  : dbus_rdata[7:0]);
  assign ld_half = m_off[1] ? dbus_rdata[31:16] : dbus_rdata[15:0];
  always_comb begin
    case (m_funct3)
      3'b000:  load_data = {{24{ld_byte[7]}}, ld_byte};    // LB
      3'b001:  load_data = {{16{ld_half[15]}}, ld_half};   // LH
      3'b100:  load_data = {24'd0, ld_byte};               // LBU
      3'b101:  load_data = {16'd0, ld_half};               // LHU
      default: load_data = dbus_rdata;                     // LW
    endcase
  end

  // exception selection in MEM (pipeline exception has priority: it is older)
  assign m_csr_access = m_valid && !m_exc && (m_csr_op != raven_pkg::CSR_NONE);

  always_comb begin
    exc_take  = 1'b0;
    exc_cause = 32'd0;
    exc_tval  = 32'd0;
    if (m_valid && !irq_take) begin
      if (m_exc) begin
        exc_take = 1'b1; exc_cause = m_exc_cause; exc_tval = m_exc_tval;
      end else if (m_mem_op && m_misaligned) begin
        exc_take  = 1'b1;
        exc_cause = m_mem_write ? raven_pkg::CAUSE_STORE_MISALIGNED : raven_pkg::CAUSE_LOAD_MISALIGNED;
        exc_tval  = m_result;
      end else if (m_csr_illegal) begin
        exc_take = 1'b1; exc_cause = raven_pkg::CAUSE_ILLEGAL_INSTR; exc_tval = m_instr;
      end else if (dbus_req && dbus_err) begin
        exc_take  = 1'b1;
        exc_cause = m_mem_write ? raven_pkg::CAUSE_STORE_FAULT : raven_pkg::CAUSE_LOAD_FAULT;
        exc_tval  = m_result;
      end
    end
  end

  assign trap_take    = irq_take || exc_take;
  assign mret_take    = m_valid && m_is_mret && !trap_take;
  assign mem_redirect = trap_take || mret_take;
  assign mem_target   = trap_take ? mtvec : mepc;

  csr_unit u_csr (
    .clk, .rst_n,
    .csr_access    (m_csr_access),
    .csr_commit    (!trap_take && !freeze),
    .csr_op        (m_csr_op),
    .csr_addr      (m_instr[31:20]),
    .csr_wsrc      (m_csr_src),
    .csr_src_zero  (m_instr[19:15] == 5'd0),
    .csr_rdata     (csr_rdata),
    .csr_illegal   (m_csr_illegal),
    .trap_take     (trap_take),
    .trap_cause    (irq_take ? raven_pkg::CAUSE_M_EXT_IRQ : exc_cause),
    .trap_pc       (m_pc),
    .trap_tval     (irq_take ? 32'd0 : exc_tval),
    .mret_take     (mret_take),
    .mtvec_o       (mtvec),
    .mepc_o        (mepc),
    .ext_irq       (ext_irq),
    .irq_pending   (irq_pending),
    .instr_retired (w_valid && w_fresh)
  );

  logic [31:0] m_wb_data;
  always_comb begin
    case (m_wb_sel)
      raven_pkg::WB_MEM:  m_wb_data = load_data;
      raven_pkg::WB_CSR:  m_wb_data = csr_rdata;
      default: m_wb_data = m_result;
    endcase
  end

  // MEM/WB ---------------------------------------------------------------------
  mem_wb_reg u_mem_wb (
    .clk, .rst_n,
    .hold        (freeze),
    .valid_i     (m_valid && !trap_take),
    .pc_i        (m_pc),
    .instr_i     (m_instr),
    .rd_i        (m_rd),
    .reg_write_i (m_reg_write),
    .wb_data_i   (m_wb_data),
    .valid_o     (w_valid),
    .fresh_o     (w_fresh),
    .pc_o        (w_pc),
    .instr_o     (w_instr),
    .rd_o        (w_rd),
    .reg_write_o (w_reg_write),
    .wb_data_o   (w_data)
  );

  // ===========================================================================
  // WB stage / retirement trace
  // ===========================================================================
  assign rvfi_valid   = w_valid && w_fresh;
  assign rvfi_pc      = w_pc;
  assign rvfi_instr   = w_instr;
  assign rvfi_rd_we   = w_reg_write && (w_rd != 5'd0);
  assign rvfi_rd      = w_rd;
  assign rvfi_rd_data = w_data;
  assign trap_valid   = trap_take;
  assign trap_cause_o = irq_take ? raven_pkg::CAUSE_M_EXT_IRQ : exc_cause;

endmodule
