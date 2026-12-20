// =============================================================================
// RAVEN SoC - Result Buffer
// Holds one post-processed output row (DIM x 32-bit) captured in parallel
// from the post-processing lanes, then streamed out word by word by the DMA.
//   INT32 mode : word j = element j
//   INT8  mode : word w = {e[4w+3][7:0], e[4w+2][7:0], e[4w+1][7:0], e[4w][7:0]}
// Elements beyond N are already zeroed by the controller.
// =============================================================================
module result_buffer #(
  parameter int DIM = 8
)(
  input  logic                   clk,
  input  logic                   rst_n,
  input  logic                   capture,
  input  logic [DIM*32-1:0]      row_i,
  input  logic                   int8_mode,
  input  logic [$clog2(DIM)-1:0] rd_word,
  output logic [31:0]            rd_data
);

  logic [DIM*32-1:0] row_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)       row_q <= '0;
    else if (capture) row_q <= row_i;
  end

  logic [DIM*8-1:0] packed8;
  always_comb begin
    for (int j = 0; j < DIM; j++) packed8[j*8 +: 8] = row_q[j*32 +: 8];
  end

  always_comb begin
    if (int8_mode) rd_data = (32'(rd_word) < DIM/4) ? packed8[rd_word*32 +: 32] : 32'd0;
    else           rd_data = row_q[rd_word*32 +: 32];
  end

endmodule
