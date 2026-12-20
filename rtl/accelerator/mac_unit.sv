// =============================================================================
// RAVEN SoC - INT8 Multiply-Accumulate Unit
// acc_out = acc_in + (a * b), signed. The 8x8 product is 16 bits; it is
// sign-extended to the accumulator width ACC_W.
// With K <= 8 the worst-case magnitude is 8 * 128 * 128 = 131072 (< 2^18),
// so ACC_W >= 19 can never overflow (see docs/ppa_analysis.md).
// =============================================================================
module mac_unit #(
  parameter int ACC_W = 32
)(
  input  logic signed [7:0]       a,
  input  logic signed [7:0]       b,
  input  logic signed [ACC_W-1:0] acc_in,
  output logic signed [ACC_W-1:0] acc_out
);

  logic signed [15:0]      product;
  logic signed [ACC_W-1:0] product_ext;
  assign product     = a * b;
  assign product_ext = {{(ACC_W-16){product[15]}}, product};   // sign extension
  assign acc_out     = acc_in + product_ext;

endmodule
