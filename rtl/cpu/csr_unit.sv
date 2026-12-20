// =============================================================================
// RAVEN SoC - Machine-mode CSR Unit (Zicsr subset)
// Implements the M-mode CSRs needed for trap/interrupt handling and
// performance measurement. Accessed from the MEM stage of the pipeline.
//
//   mstatus  : MIE(3), MPIE(7); MPP(12:11) reads as 2'b11 (M-mode only)
//   mie      : MEIE(11)            mip : MEIP(11) (read-only, from INTC)
//   mtvec    : direct mode only (bits [1:0] read as 0)
//   mepc, mcause, mtval, mscratch
//   mcycle/h, minstret/h (+ read-only user aliases cycle/instret)
//   misa, mvendorid, marchid, mimpid, mhartid (read-only)
// Accesses to unimplemented CSRs, or writes to read-only CSRs, are reported
// as illegal so the core raises an illegal-instruction exception.
// =============================================================================
module csr_unit
(
  input  logic        clk,
  input  logic        rst_n,
  // CSR instruction access (MEM stage)
  input  logic        csr_access,     // valid CSR instruction in MEM
  input  logic        csr_commit,     // access commits (no trap this cycle)
  input  logic [1:0]  csr_op,
  input  logic [11:0] csr_addr,
  input  logic [31:0] csr_wsrc,       // rs1 value or zero-extended zimm
  input  logic        csr_src_zero,   // rs1 field == 0 (CSRRS/CSRRC do not write)
  output logic [31:0] csr_rdata,
  output logic        csr_illegal,
  // trap interface
  input  logic        trap_take,
  input  logic [31:0] trap_cause,
  input  logic [31:0] trap_pc,
  input  logic [31:0] trap_tval,
  input  logic        mret_take,
  output logic [31:0] mtvec_o,
  output logic [31:0] mepc_o,
  // interrupts
  input  logic        ext_irq,
  output logic        irq_pending,
  // counters
  input  logic        instr_retired
);

  logic        mstatus_mie, mstatus_mpie;
  logic        mie_meie;
  logic [31:0] mtvec, mepc, mcause, mtval, mscratch;
  logic [63:0] mcycle, minstret;

  // ---------------------------------------------------------------------------
  // Read mux + legality
  // ---------------------------------------------------------------------------
  logic known, read_only, wants_write;

  // include an instruction retiring in WB this very cycle (it is older than
  // the CSR instruction in MEM), so minstret reads are architecturally exact
  logic [63:0] minstret_rd;
  assign minstret_rd = minstret + {63'd0, instr_retired};

  always_comb begin
    known     = 1'b1;
    csr_rdata = 32'd0;
    case (csr_addr)
      raven_pkg::CSR_MSTATUS  : csr_rdata = {19'd0, 2'b11, 3'd0, mstatus_mpie, 3'd0, mstatus_mie, 3'd0};
      raven_pkg::CSR_MISA     : csr_rdata = 32'h4000_0100;                    // MXL=1 (RV32), 'I'
      raven_pkg::CSR_MIE      : csr_rdata = {20'd0, mie_meie, 11'd0};
      raven_pkg::CSR_MTVEC    : csr_rdata = {mtvec[31:2], 2'b00};
      raven_pkg::CSR_MSCRATCH : csr_rdata = mscratch;
      raven_pkg::CSR_MEPC     : csr_rdata = {mepc[31:2], 2'b00};
      raven_pkg::CSR_MCAUSE   : csr_rdata = mcause;
      raven_pkg::CSR_MTVAL    : csr_rdata = mtval;
      raven_pkg::CSR_MIP      : csr_rdata = {20'd0, ext_irq, 11'd0};
      raven_pkg::CSR_MCYCLE, raven_pkg::CSR_CYCLE       : csr_rdata = mcycle[31:0];
      raven_pkg::CSR_MCYCLEH, raven_pkg::CSR_CYCLEH     : csr_rdata = mcycle[63:32];
      raven_pkg::CSR_MINSTRET, raven_pkg::CSR_INSTRET   : csr_rdata = minstret_rd[31:0];
      raven_pkg::CSR_MINSTRETH, raven_pkg::CSR_INSTRETH : csr_rdata = minstret_rd[63:32];
      raven_pkg::CSR_MVENDORID, raven_pkg::CSR_MARCHID, raven_pkg::CSR_MIMPID, raven_pkg::CSR_MHARTID: csr_rdata = 32'd0;
      default      : known = 1'b0;
    endcase
  end

  assign read_only   = (csr_addr[11:10] == 2'b11);
  assign wants_write = (csr_op == raven_pkg::CSR_RW) || !csr_src_zero;
  assign csr_illegal = csr_access && (!known || (read_only && wants_write));

  // new value for read-modify-write
  logic [31:0] csr_wdata;
  always_comb begin
    case (csr_op)
      raven_pkg::CSR_RW : csr_wdata = csr_wsrc;
      raven_pkg::CSR_RS : csr_wdata = csr_rdata |  csr_wsrc;
      raven_pkg::CSR_RC : csr_wdata = csr_rdata & ~csr_wsrc;
      default: csr_wdata = csr_rdata;
    endcase
  end

  logic csr_we;
  assign csr_we = csr_access && csr_commit && wants_write && !csr_illegal;

  // ---------------------------------------------------------------------------
  // State update. Priority: trap entry > MRET > CSR instruction write.
  // ---------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mstatus_mie  <= 1'b0;
      mstatus_mpie <= 1'b0;
      mie_meie     <= 1'b0;
      mtvec        <= 32'd0;
      mepc         <= 32'd0;
      mcause       <= 32'd0;
      mtval        <= 32'd0;
      mscratch     <= 32'd0;
    end else if (trap_take) begin
      mepc         <= trap_pc;
      mcause       <= trap_cause;
      mtval        <= trap_tval;
      mstatus_mpie <= mstatus_mie;
      mstatus_mie  <= 1'b0;
    end else if (mret_take) begin
      mstatus_mie  <= mstatus_mpie;
      mstatus_mpie <= 1'b1;
    end else if (csr_we) begin
      case (csr_addr)
        raven_pkg::CSR_MSTATUS : begin
          mstatus_mie  <= csr_wdata[3];
          mstatus_mpie <= csr_wdata[7];
        end
        raven_pkg::CSR_MIE      : mie_meie <= csr_wdata[11];
        raven_pkg::CSR_MTVEC    : mtvec    <= {csr_wdata[31:2], 2'b00};
        raven_pkg::CSR_MSCRATCH : mscratch <= csr_wdata;
        raven_pkg::CSR_MEPC     : mepc     <= {csr_wdata[31:2], 2'b00};
        raven_pkg::CSR_MCAUSE   : mcause   <= csr_wdata;
        raven_pkg::CSR_MTVAL    : mtval    <= csr_wdata;
        default      : ;
      endcase
    end
  end

  // Counters (writable through the machine-mode addresses)
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mcycle   <= 64'd0;
      minstret <= 64'd0;
    end else begin
      if (csr_we && csr_addr == raven_pkg::CSR_MCYCLE)        mcycle <= {mcycle[63:32], csr_wdata};
      else if (csr_we && csr_addr == raven_pkg::CSR_MCYCLEH)  mcycle <= {csr_wdata, mcycle[31:0]};
      else                                         mcycle <= mcycle + 64'd1;

      if (csr_we && csr_addr == raven_pkg::CSR_MINSTRET)       minstret <= {minstret[63:32], csr_wdata};
      else if (csr_we && csr_addr == raven_pkg::CSR_MINSTRETH) minstret <= {csr_wdata, minstret[31:0]};
      else if (instr_retired)                       minstret <= minstret + 64'd1;
    end
  end

  assign mtvec_o     = {mtvec[31:2], 2'b00};
  assign mepc_o      = {mepc[31:2], 2'b00};
  assign irq_pending = mstatus_mie && mie_meie && ext_irq;

endmodule
