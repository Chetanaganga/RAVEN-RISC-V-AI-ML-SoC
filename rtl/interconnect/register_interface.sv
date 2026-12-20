// =============================================================================
// RAVEN SoC - Accelerator Register Interface (memory-mapped CSR block)
// RAVEN Simple Bus slave: single-cycle, combinational read data, writes on
// the clock edge. Byte enables are honoured on read/write registers.
// Register map (offsets from raven_pkg::ACC_BASE, see docs/register_map.md):
//   0x00 CTRL    [0] START (W1, self-clearing)  [1] RELU_EN  [2] BIAS_EN
//                [3] OUT_INT8  [4] IRQ_EN
//   0x04 STATUS  [0] BUSY (RO)  [1] DONE (W1C)  [2] ERR (W1C)
//   0x08 A_ADDR  0x0C B_ADDR  0x10 C_ADDR  0x14 BIAS_ADDR   (byte addresses)
//   0x18 DIMS    [3:0] M  [11:8] K  [19:16] N   (each 1..8)
//   0x1C QUANT   [4:0] SHIFT
//   0x20 IRQ     [0] DONE_IRQ pending (W1C)
//   0x24 CYCLES  (RO) cycles taken by the last operation
//   0x28 ID      (RO) 0x52414E41
// =============================================================================
module register_interface
(
  input  logic        clk,
  input  logic        rst_n,
  // bus slave
  input  logic        req,
  input  logic        we,
  input  logic [3:0]  be,
  input  logic [7:0]  addr,
  input  logic [31:0] wdata,
  output logic [31:0] rdata,
  // configuration to the controller
  output logic        start,
  output logic        relu_en,
  output logic        bias_en,
  output logic        out_int8,
  output logic [31:0] a_addr,
  output logic [31:0] b_addr,
  output logic [31:0] c_addr,
  output logic [31:0] bias_addr,
  output logic [3:0]  dim_m,
  output logic [3:0]  dim_k,
  output logic [3:0]  dim_n,
  output logic [4:0]  shift,
  // status from the controller
  input  logic        busy,
  input  logic        op_done,     // 1-cycle pulse at end of operation
  input  logic        op_err,      // qualifies op_done
  input  logic [31:0] op_cycles,
  // interrupt
  output logic        irq
);

  logic        irq_en, done_q, err_q, irq_pend;
  logic        relu_q, bias_q, int8_q;
  logic [31:0] cycles_q;

  logic [31:0] bmask;
  assign bmask = {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};

  function automatic logic [31:0] merge(input logic [31:0] old, input logic [31:0] nw,
                                        input logic [31:0] m);
    merge = (old & ~m) | (nw & m);
  endfunction

  logic wr;
  assign wr = req && we;

  // start pulse: write of 1 to CTRL[0] while idle
  assign start = wr && (addr == raven_pkg::ACC_REG_CTRL) && be[0] && wdata[0] && !busy;

  // Mode bits seen by the controller: a CTRL write that also sets START must
  // use the mode bits of that same write (the registers update on this edge).
  assign relu_en  = start ? wdata[1] : relu_q;
  assign bias_en  = start ? wdata[2] : bias_q;
  assign out_int8 = start ? wdata[3] : int8_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      relu_q <= 1'b0; bias_q <= 1'b0; int8_q <= 1'b0; irq_en <= 1'b0;
      a_addr <= '0; b_addr <= '0; c_addr <= '0; bias_addr <= '0;
      dim_m <= 4'd8; dim_k <= 4'd8; dim_n <= 4'd8; shift <= '0;
    end else if (wr) begin
      case (addr)
        raven_pkg::ACC_REG_CTRL: if (be[0]) begin
          relu_q <= wdata[1]; bias_q <= wdata[2]; int8_q <= wdata[3]; irq_en <= wdata[4];
        end
        raven_pkg::ACC_REG_A_ADDR: a_addr    <= merge(a_addr, wdata, bmask);
        raven_pkg::ACC_REG_B_ADDR: b_addr    <= merge(b_addr, wdata, bmask);
        raven_pkg::ACC_REG_C_ADDR: c_addr    <= merge(c_addr, wdata, bmask);
        raven_pkg::ACC_REG_BIAS:   bias_addr <= merge(bias_addr, wdata, bmask);
        raven_pkg::ACC_REG_DIMS: begin
          if (be[0]) dim_m <= wdata[3:0];
          if (be[1]) dim_k <= wdata[11:8];
          if (be[2]) dim_n <= wdata[19:16];
        end
        raven_pkg::ACC_REG_QUANT:  if (be[0]) shift <= wdata[4:0];
        default: ;
      endcase
    end
  end

  // status / interrupt flags: hardware set has priority over software clear
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      done_q <= 1'b0; err_q <= 1'b0; irq_pend <= 1'b0; cycles_q <= '0;
    end else begin
      if (start) begin
        done_q <= 1'b0; err_q <= 1'b0;
      end else if (op_done) begin
        done_q <= 1'b1; err_q <= op_err; cycles_q <= op_cycles;
      end else if (wr && addr == raven_pkg::ACC_REG_STATUS && be[0]) begin
        if (wdata[1]) done_q <= 1'b0;
        if (wdata[2]) err_q  <= 1'b0;
      end

      if (op_done)                                                 irq_pend <= 1'b1;
      else if (wr && addr == raven_pkg::ACC_REG_IRQ && be[0] && wdata[0])     irq_pend <= 1'b0;
    end
  end

  assign irq = irq_pend && irq_en;

  always_comb begin
    case (addr)
      raven_pkg::ACC_REG_CTRL:   rdata = {27'd0, irq_en, int8_q, bias_q, relu_q, 1'b0};
      raven_pkg::ACC_REG_STATUS: rdata = {29'd0, err_q, done_q, busy};
      raven_pkg::ACC_REG_A_ADDR: rdata = a_addr;
      raven_pkg::ACC_REG_B_ADDR: rdata = b_addr;
      raven_pkg::ACC_REG_C_ADDR: rdata = c_addr;
      raven_pkg::ACC_REG_BIAS:   rdata = bias_addr;
      raven_pkg::ACC_REG_DIMS:   rdata = {12'd0, dim_n, 4'd0, dim_k, 4'd0, dim_m};
      raven_pkg::ACC_REG_QUANT:  rdata = {27'd0, shift};
      raven_pkg::ACC_REG_IRQ:    rdata = {31'd0, irq_pend};
      raven_pkg::ACC_REG_CYCLES: rdata = cycles_q;
      raven_pkg::ACC_REG_ID:     rdata = raven_pkg::ACC_ID_VALUE;
      default:        rdata = 32'd0;
    endcase
  end

endmodule
