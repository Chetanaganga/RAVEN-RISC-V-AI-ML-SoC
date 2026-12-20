// =============================================================================
// RAVEN SoC - Activation Unit (bias addition + optional ReLU)
//   y = relu_en ? max(0, sat32(acc + bias)) : sat32(acc + bias)
// The addition is performed at 33 bits and saturated to the INT32 range so
// a large bias can never wrap around.
// =============================================================================
module activation_unit (
  input  logic signed [31:0] acc,
  input  logic signed [31:0] bias,
  input  logic               relu_en,
  output logic signed [31:0] y
);

  localparam logic signed [31:0] INT32_MAX = 32'sh7FFF_FFFF;
  localparam logic signed [31:0] INT32_MIN = 32'sh8000_0000;

  logic signed [32:0] sum;
  logic signed [31:0] sat;

  assign sum = {acc[31], acc} + {bias[31], bias};

  always_comb begin
    if (sum[32] != sum[31]) sat = sum[32] ? INT32_MIN : INT32_MAX;   // overflow
    else                    sat = sum[31:0];
    y = (relu_en && sat[31]) ? 32'sd0 : sat;
  end

endmodule
