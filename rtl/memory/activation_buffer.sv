// =============================================================================
// RAVEN SoC - Activation Buffer (matrix A, INT8)
// 8 x 8 signed INT8 storage, written one 32-bit word (4 elements) at a time
// by the accelerator DMA. Row r occupies words 2r (cols 0-3) and 2r+1
// (cols 4-7); byte 0 of a word is the lowest column (little-endian).
// All 64 elements are exposed in parallel to the systolic feeder.
//   element (r,c) = data_o[(r*8+c)*8 +: 8]
// =============================================================================
module activation_buffer #(
  parameter int DIM = 8
)(
  input  logic                   clk,
  input  logic                   rst_n,
  input  logic                   we,
  input  logic [$clog2(DIM*DIM/4)-1:0] waddr,      // word index
  input  logic [31:0]            wdata,
  output logic [DIM*DIM*8-1:0]   data_o
);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)  data_o <= '0;
    else if (we) data_o[waddr*32 +: 32] <= wdata;
  end

endmodule
