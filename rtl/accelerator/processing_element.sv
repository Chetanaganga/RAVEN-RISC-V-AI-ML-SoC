// =============================================================================
// RAVEN SoC - Systolic Processing Element (output-stationary)
//   * a flows left -> right, b flows top -> bottom (one register each)
//   * acc accumulates a*b every enabled cycle and stays in place
//   * clr synchronously zeroes acc and the pass-through registers
// =============================================================================
module processing_element #(
  parameter int ACC_W = 32
)(
  input  logic                    clk,
  input  logic                    rst_n,
  input  logic                    en,
  input  logic                    clr,
  input  logic signed [7:0]       a_in,
  input  logic signed [7:0]       b_in,
  output logic signed [7:0]       a_out,
  output logic signed [7:0]       b_out,
  output logic signed [ACC_W-1:0] acc
);

  logic signed [ACC_W-1:0] acc_next;

  mac_unit #(.ACC_W(ACC_W)) u_mac (
    .a       (a_in),
    .b       (b_in),
    .acc_in  (acc),
    .acc_out (acc_next)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      a_out <= '0;
      b_out <= '0;
      acc   <= '0;
    end else if (clr) begin
      a_out <= '0;
      b_out <= '0;
      acc   <= '0;
    end else if (en) begin
      a_out <= a_in;
      b_out <= b_in;
      acc   <= acc_next;
    end
  end

endmodule
