// =============================================================================
// RAVEN SoC - Requantization Unit (INT32 -> INT8)
//   shift == 0 : y = sat8(x)
//   shift  > 0 : y = sat8( (x + 2^(shift-1)) >>> shift )   (round half up)
// Computed at 33 bits so the rounding offset cannot overflow.
// Saturation range: [-128, 127].
// =============================================================================
module quantization_unit (
  input  logic signed [31:0] x,
  input  logic        [4:0]  shift,
  output logic signed [7:0]  y
);

  logic signed [32:0] xr, rnd;
  logic signed [32:0] shifted;

  assign rnd     = (shift == 5'd0) ? 33'sd0 : (33'sd1 <<< (shift - 5'd1));
  assign xr      = {x[31], x} + rnd;
  assign shifted = xr >>> shift;

  always_comb begin
    if (shifted > 33'sd127)       y = 8'sd127;
    else if (shifted < -33'sd128) y = -8'sd128;
    else                          y = shifted[7:0];
  end

endmodule
