// =============================================================================
// RAVEN SoC - Pipeline Registers
// One module per pipeline boundary. Every register supports:
//   hold  : keep current contents (stall / bus freeze)
//   flush : load a bubble (valid=0, no side-effect controls)
// hold has priority over flush; the core never asserts flush on a boundary
// it is holding except during a bus freeze, where the flush is re-issued.
// =============================================================================

// ----------------------------------------------------------------------------- IF/ID
module if_id_reg (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        hold,
  input  logic        flush,
  input  logic        valid_i,
  input  logic [31:0] pc_i,
  input  logic [31:0] instr_i,
  input  logic        fault_i,
  output logic        valid_o,
  output logic [31:0] pc_o,
  output logic [31:0] instr_o,
  output logic        fault_o
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_o <= 1'b0; pc_o <= 32'd0; instr_o <= 32'h0000_0013; fault_o <= 1'b0;
    end else if (hold) begin
      // keep
    end else if (flush) begin
      valid_o <= 1'b0; instr_o <= 32'h0000_0013; fault_o <= 1'b0;
    end else begin
      valid_o <= valid_i; pc_o <= pc_i; instr_o <= instr_i; fault_o <= fault_i;
    end
  end
endmodule

// ----------------------------------------------------------------------------- ID/EX
module id_ex_reg (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        hold,
  input  logic        flush,
  // data
  input  logic        valid_i,
  input  logic [31:0] pc_i,
  input  logic [31:0] instr_i,
  input  logic [31:0] rs1_val_i,
  input  logic [31:0] rs2_val_i,
  input  logic [31:0] imm_i,
  input  logic [4:0]  rs1_i,
  input  logic [4:0]  rs2_i,
  input  logic [4:0]  rd_i,
  input  logic [2:0]  funct3_i,
  // control
  input  logic        reg_write_i,
  input  logic [1:0]  alu_src_a_i,
  input  logic        alu_src_b_i,
  input  logic [3:0]  alu_op_i,
  input  logic        mem_read_i,
  input  logic        mem_write_i,
  input  logic        branch_i,
  input  logic        jal_i,
  input  logic        jalr_i,
  input  logic [1:0]  wb_sel_i,
  input  logic [1:0]  csr_op_i,
  input  logic        csr_imm_i,
  input  logic        is_mret_i,
  input  logic        exc_i,
  input  logic [31:0] exc_cause_i,
  input  logic [31:0] exc_tval_i,
  output logic        valid_o,
  output logic [31:0] pc_o,
  output logic [31:0] instr_o,
  output logic [31:0] rs1_val_o,
  output logic [31:0] rs2_val_o,
  output logic [31:0] imm_o,
  output logic [4:0]  rs1_o,
  output logic [4:0]  rs2_o,
  output logic [4:0]  rd_o,
  output logic [2:0]  funct3_o,
  output logic        reg_write_o,
  output logic [1:0]  alu_src_a_o,
  output logic        alu_src_b_o,
  output logic [3:0]  alu_op_o,
  output logic        mem_read_o,
  output logic        mem_write_o,
  output logic        branch_o,
  output logic        jal_o,
  output logic        jalr_o,
  output logic [1:0]  wb_sel_o,
  output logic [1:0]  csr_op_o,
  output logic        csr_imm_o,
  output logic        is_mret_o,
  output logic        exc_o,
  output logic [31:0] exc_cause_o,
  output logic [31:0] exc_tval_o
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_o <= 1'b0; pc_o <= '0; instr_o <= 32'h0000_0013; rs1_val_o <= '0; rs2_val_o <= '0;
      imm_o <= '0; rs1_o <= '0; rs2_o <= '0; rd_o <= '0; funct3_o <= '0;
      reg_write_o <= 1'b0; alu_src_a_o <= '0; alu_src_b_o <= 1'b0; alu_op_o <= '0;
      mem_read_o <= 1'b0; mem_write_o <= 1'b0; branch_o <= 1'b0; jal_o <= 1'b0; jalr_o <= 1'b0;
      wb_sel_o <= '0; csr_op_o <= '0; csr_imm_o <= 1'b0; is_mret_o <= 1'b0;
      exc_o <= 1'b0; exc_cause_o <= '0; exc_tval_o <= '0;
    end else if (hold) begin
      // keep
    end else if (flush) begin
      valid_o <= 1'b0; instr_o <= 32'h0000_0013; reg_write_o <= 1'b0; mem_read_o <= 1'b0;
      mem_write_o <= 1'b0; branch_o <= 1'b0; jal_o <= 1'b0; jalr_o <= 1'b0;
      csr_op_o <= '0; is_mret_o <= 1'b0; exc_o <= 1'b0; rd_o <= '0;
    end else begin
      valid_o <= valid_i; pc_o <= pc_i; instr_o <= instr_i; rs1_val_o <= rs1_val_i;
      rs2_val_o <= rs2_val_i; imm_o <= imm_i; rs1_o <= rs1_i; rs2_o <= rs2_i; rd_o <= rd_i;
      funct3_o <= funct3_i; reg_write_o <= reg_write_i; alu_src_a_o <= alu_src_a_i;
      alu_src_b_o <= alu_src_b_i; alu_op_o <= alu_op_i; mem_read_o <= mem_read_i;
      mem_write_o <= mem_write_i; branch_o <= branch_i; jal_o <= jal_i; jalr_o <= jalr_i;
      wb_sel_o <= wb_sel_i; csr_op_o <= csr_op_i; csr_imm_o <= csr_imm_i;
      is_mret_o <= is_mret_i; exc_o <= exc_i; exc_cause_o <= exc_cause_i;
      exc_tval_o <= exc_tval_i;
    end
  end
endmodule

// ----------------------------------------------------------------------------- EX/MEM
module ex_mem_reg (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        hold,
  input  logic        flush,
  input  logic        valid_i,
  input  logic [31:0] pc_i,
  input  logic [31:0] instr_i,
  input  logic [31:0] result_i,
  input  logic [31:0] store_data_i,
  input  logic [31:0] csr_src_i,
  input  logic [4:0]  rd_i,
  input  logic [2:0]  funct3_i,
  input  logic        reg_write_i,
  input  logic        mem_read_i,
  input  logic        mem_write_i,
  input  logic [1:0]  wb_sel_i,
  input  logic [1:0]  csr_op_i,
  input  logic        is_mret_i,
  input  logic        exc_i,
  input  logic [31:0] exc_cause_i,
  input  logic [31:0] exc_tval_i,
  output logic        valid_o,
  output logic [31:0] pc_o,
  output logic [31:0] instr_o,
  output logic [31:0] result_o,
  output logic [31:0] store_data_o,
  output logic [31:0] csr_src_o,
  output logic [4:0]  rd_o,
  output logic [2:0]  funct3_o,
  output logic        reg_write_o,
  output logic        mem_read_o,
  output logic        mem_write_o,
  output logic [1:0]  wb_sel_o,
  output logic [1:0]  csr_op_o,
  output logic        is_mret_o,
  output logic        exc_o,
  output logic [31:0] exc_cause_o,
  output logic [31:0] exc_tval_o
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_o <= 1'b0; pc_o <= '0; instr_o <= 32'h0000_0013; result_o <= '0; store_data_o <= '0;
      csr_src_o <= '0; rd_o <= '0; funct3_o <= '0; reg_write_o <= 1'b0; mem_read_o <= 1'b0;
      mem_write_o <= 1'b0; wb_sel_o <= '0; csr_op_o <= '0; is_mret_o <= 1'b0;
      exc_o <= 1'b0; exc_cause_o <= '0; exc_tval_o <= '0;
    end else if (hold) begin
      // keep
    end else if (flush) begin
      valid_o <= 1'b0; instr_o <= 32'h0000_0013; reg_write_o <= 1'b0; mem_read_o <= 1'b0;
      mem_write_o <= 1'b0; csr_op_o <= '0; is_mret_o <= 1'b0; exc_o <= 1'b0; rd_o <= '0;
    end else begin
      valid_o <= valid_i; pc_o <= pc_i; instr_o <= instr_i; result_o <= result_i;
      store_data_o <= store_data_i; csr_src_o <= csr_src_i; rd_o <= rd_i; funct3_o <= funct3_i;
      reg_write_o <= reg_write_i; mem_read_o <= mem_read_i; mem_write_o <= mem_write_i;
      wb_sel_o <= wb_sel_i; csr_op_o <= csr_op_i; is_mret_o <= is_mret_i; exc_o <= exc_i;
      exc_cause_o <= exc_cause_i; exc_tval_o <= exc_tval_i;
    end
  end
endmodule

// ----------------------------------------------------------------------------- MEM/WB
// 'fresh' marks the first cycle an instruction sits in WB; while the pipeline
// is frozen by a bus wait the register holds and 'fresh' drops, so retirement
// (minstret, trace) is counted exactly once. Re-writing the register file
// with the same value during a freeze is harmless.
module mem_wb_reg (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        hold,
  input  logic        valid_i,
  input  logic [31:0] pc_i,
  input  logic [31:0] instr_i,
  input  logic [4:0]  rd_i,
  input  logic        reg_write_i,
  input  logic [31:0] wb_data_i,
  output logic        valid_o,
  output logic        fresh_o,
  output logic [31:0] pc_o,
  output logic [31:0] instr_o,
  output logic [4:0]  rd_o,
  output logic        reg_write_o,
  output logic [31:0] wb_data_o
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_o <= 1'b0; fresh_o <= 1'b0; pc_o <= '0; instr_o <= 32'h0000_0013; rd_o <= '0;
      reg_write_o <= 1'b0; wb_data_o <= '0;
    end else if (hold) begin
      fresh_o <= 1'b0;
    end else begin
      valid_o <= valid_i; fresh_o <= valid_i; pc_o <= pc_i; instr_o <= instr_i; rd_o <= rd_i;
      reg_write_o <= reg_write_i; wb_data_o <= wb_data_i;
    end
  end
endmodule
