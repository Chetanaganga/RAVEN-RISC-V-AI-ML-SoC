// =============================================================================
// RAVEN SoC - AI/ML Accelerator Top ("RANA": RAVEN Neural Accelerator)
//
//   bus slave (CSRs) --> register_interface --> accelerator_controller
//                                                  |  DMA master (to DMEM)
//   activation_buffer (A) --+                      |
//   weight_buffer (B,bias) -+--> feeder --> systolic_array (8x8 INT8 MACs)
//                                                  |
//          row select -> 8 x [activation_unit -> quantization_unit]
//                                                  |
//                                           result_buffer --> DMA write
// =============================================================================
module ai_accelerator #(
  parameter int DIM   = 8,
  parameter int ACC_W = 20     // >= 19 is overflow-free for K <= 8 (see mac_unit)
)(
  input  logic        clk,
  input  logic        rst_n,
  // CSR slave port
  input  logic        s_req,
  input  logic        s_we,
  input  logic [3:0]  s_be,
  input  logic [7:0]  s_addr,
  input  logic [31:0] s_wdata,
  output logic [31:0] s_rdata,
  // DMA master port
  output logic        m_req,
  output logic        m_we,
  output logic [31:0] m_addr,
  output logic [31:0] m_wdata,
  input  logic        m_gnt,
  input  logic [31:0] m_rdata,
  input  logic        m_err,
  // status
  output logic        irq,
  output logic        busy
);

  // ---------------------------------------------------------------------------
  // Register interface
  // ---------------------------------------------------------------------------
  logic        start, cfg_relu, cfg_bias, cfg_int8;
  logic [31:0] cfg_a, cfg_b, cfg_c, cfg_bias_addr;
  logic [3:0]  cfg_m, cfg_k, cfg_n;
  logic [4:0]  cfg_shift;
  logic        op_done, op_err;
  logic [31:0] op_cycles;

  register_interface u_regs (
    .clk, .rst_n,
    .req       (s_req),
    .we        (s_we),
    .be        (s_be),
    .addr      (s_addr),
    .wdata     (s_wdata),
    .rdata     (s_rdata),
    .start     (start),
    .relu_en   (cfg_relu),
    .bias_en   (cfg_bias),
    .out_int8  (cfg_int8),
    .a_addr    (cfg_a),
    .b_addr    (cfg_b),
    .c_addr    (cfg_c),
    .bias_addr (cfg_bias_addr),
    .dim_m     (cfg_m),
    .dim_k     (cfg_k),
    .dim_n     (cfg_n),
    .shift     (cfg_shift),
    .busy      (busy),
    .op_done   (op_done),
    .op_err    (op_err),
    .op_cycles (op_cycles),
    .irq       (irq)
  );

  // ---------------------------------------------------------------------------
  // Controller
  // ---------------------------------------------------------------------------
  localparam int WAW = $clog2(DIM*DIM/4);
  localparam int RW  = $clog2(DIM);

  logic                 relu_en, out_int8;
  logic [4:0]           shift;
  logic [3:0]           dim_n;
  logic                 act_we, wt_we, bias_we, bias_clear;
  logic [WAW-1:0]       buf_waddr;
  logic [31:0]          buf_wdata;
  logic [DIM*DIM*8-1:0] act_data, wt_data;
  logic [DIM*32-1:0]    bias_data;
  logic                 sa_en, sa_clr;
  logic [DIM*8-1:0]     a_row, b_col;
  logic [RW-1:0]        row_sel, res_word;
  logic                 res_capture;
  logic [31:0]          res_data;

  accelerator_controller #(.DIM(DIM)) u_ctrl (
    .clk, .rst_n,
    .start       (start),
    .relu_en_i   (cfg_relu),
    .bias_en_i   (cfg_bias),
    .out_int8_i  (cfg_int8),
    .a_addr_i    (cfg_a),
    .b_addr_i    (cfg_b),
    .c_addr_i    (cfg_c),
    .bias_addr_i (cfg_bias_addr),
    .dim_m_i     (cfg_m),
    .dim_k_i     (cfg_k),
    .dim_n_i     (cfg_n),
    .shift_i     (cfg_shift),
    .busy        (busy),
    .op_done     (op_done),
    .op_err      (op_err),
    .op_cycles   (op_cycles),
    .relu_en     (relu_en),
    .out_int8    (out_int8),
    .shift       (shift),
    .dim_n       (dim_n),
    .dma_req     (m_req),
    .dma_we      (m_we),
    .dma_addr    (m_addr),
    .dma_wdata   (m_wdata),
    .dma_gnt     (m_gnt),
    .dma_rdata   (m_rdata),
    .dma_err     (m_err),
    .act_we      (act_we),
    .wt_we       (wt_we),
    .buf_waddr   (buf_waddr),
    .bias_we     (bias_we),
    .bias_clear  (bias_clear),
    .buf_wdata   (buf_wdata),
    .act_data    (act_data),
    .wt_data     (wt_data),
    .sa_en       (sa_en),
    .sa_clr      (sa_clr),
    .a_row       (a_row),
    .b_col       (b_col),
    .row_sel     (row_sel),
    .res_capture (res_capture),
    .res_word    (res_word),
    .res_data    (res_data)
  );

  // ---------------------------------------------------------------------------
  // Local buffers
  // ---------------------------------------------------------------------------
  activation_buffer #(.DIM(DIM)) u_act_buf (
    .clk, .rst_n,
    .we     (act_we),
    .waddr  (buf_waddr),
    .wdata  (buf_wdata),
    .data_o (act_data)
  );

  weight_buffer #(.DIM(DIM)) u_wt_buf (
    .clk, .rst_n,
    .w_we    (wt_we),
    .w_addr  (buf_waddr),
    .w_wdata (buf_wdata),
    .b_we    (bias_we),
    .b_addr  (buf_waddr[RW-1:0]),
    .b_wdata (buf_wdata),
    .b_clear (bias_clear),
    .w_o     (wt_data),
    .bias_o  (bias_data)
  );

  // ---------------------------------------------------------------------------
  // Systolic array
  // ---------------------------------------------------------------------------
  logic [DIM*DIM*ACC_W-1:0] acc_all;

  systolic_array #(.DIM(DIM), .ACC_W(ACC_W)) u_array (
    .clk, .rst_n,
    .en    (sa_en),
    .clr   (sa_clr),
    .a_row (a_row),
    .b_col (b_col),
    .acc_o (acc_all)
  );

  // ---------------------------------------------------------------------------
  // Post-processing lanes: one per output column
  // ---------------------------------------------------------------------------
  logic [DIM*32-1:0] post_row;

  genvar j;
  generate
    for (j = 0; j < DIM; j++) begin : g_lane
      logic signed [ACC_W-1:0] acc_sel [DIM];
      logic signed [31:0]      acc_ext, act_y;
      logic signed [7:0]       q_y;

      for (genvar r = 0; r < DIM; r++) begin : g_rowmux
        assign acc_sel[r] = acc_all[(r*DIM + j)*ACC_W +: ACC_W];
      end
      logic signed [ACC_W-1:0] acc_row;
      assign acc_row = acc_sel[row_sel];
      /* verilator lint_off WIDTHEXPAND */
      assign acc_ext = acc_row;   // signed -> wider signed: sign-extended
      /* verilator lint_on WIDTHEXPAND */

      activation_unit u_act (
        .acc     (acc_ext),
        .bias    (bias_data[j*32 +: 32]),
        .relu_en (relu_en),
        .y       (act_y)
      );

      quantization_unit u_quant (
        .x     (act_y),
        .shift (shift),
        .y     (q_y)
      );

      assign post_row[j*32 +: 32] = (4'(j) >= dim_n) ? 32'd0 :
                                    out_int8 ? {{24{q_y[7]}}, q_y} : act_y;
    end
  endgenerate

  result_buffer #(.DIM(DIM)) u_res_buf (
    .clk, .rst_n,
    .capture   (res_capture),
    .row_i     (post_row),
    .int8_mode (out_int8),
    .rd_word   (res_word),
    .rd_data   (res_data)
  );

endmodule
