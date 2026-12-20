// =============================================================================
// RAVEN SoC - Weight Buffer (matrix B, INT8) + Bias Bank (INT32)
// Weight storage: identical organisation to activation_buffer
//   element (k,j) = w_o[(k*8+j)*8 +: 8]   (row k = reduction index)
// Bias bank: DIM x 32-bit signed, one entry per output column j.
//   bias j = bias_o[j*32 +: 32]
// =============================================================================
module weight_buffer #(
  parameter int DIM = 8
)(
  input  logic                         clk,
  input  logic                         rst_n,
  input  logic                         w_we,
  input  logic [$clog2(DIM*DIM/4)-1:0] w_addr,
  input  logic [31:0]                  w_wdata,
  input  logic                         b_we,
  input  logic [$clog2(DIM)-1:0]       b_addr,
  input  logic [31:0]                  b_wdata,
  input  logic                         b_clear,     // zero the bias bank (bias disabled)
  output logic [DIM*DIM*8-1:0]         w_o,
  output logic [DIM*32-1:0]            bias_o
);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)    w_o <= '0;
    else if (w_we) w_o[w_addr*32 +: 32] <= w_wdata;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)       bias_o <= '0;
    else if (b_clear) bias_o <= '0;
    else if (b_we)    bias_o[b_addr*32 +: 32] <= b_wdata;
  end

endmodule
