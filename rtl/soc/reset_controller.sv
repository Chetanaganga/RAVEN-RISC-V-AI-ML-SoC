// =============================================================================
// RAVEN SoC - Reset Controller
// * Asynchronous assertion / synchronous de-assertion (2-flop synchroniser)
//   of the external active-low reset -> sys_rst_n for all SoC logic.
// * core_rst_n additionally holds the CPU in reset until fetch_en is high,
//   allowing the program-load interface to fill IMEM/DMEM first.
// The SoC uses a single clock domain (clk); no clock gating is applied.
// =============================================================================
module reset_controller (
  input  logic clk,
  input  logic ext_rst_n,     // asynchronous, active low
  input  logic fetch_en,      // asynchronous level, synchronised here
  output logic sys_rst_n,
  output logic core_rst_n
);

  logic [1:0] rst_sync;
  always_ff @(posedge clk or negedge ext_rst_n) begin
    if (!ext_rst_n) rst_sync <= 2'b00;
    else            rst_sync <= {rst_sync[0], 1'b1};
  end
  assign sys_rst_n = rst_sync[1];

  logic [1:0] fe_sync;
  always_ff @(posedge clk or negedge sys_rst_n) begin
    if (!sys_rst_n) fe_sync <= 2'b00;
    else            fe_sync <= {fe_sync[0], fetch_en};
  end

  // core reset de-asserts synchronously once fetch_en has been seen;
  // de-asserting fetch_en later puts the core back into reset.
  logic core_rst_q;
  always_ff @(posedge clk or negedge sys_rst_n) begin
    if (!sys_rst_n) core_rst_q <= 1'b0;
    else            core_rst_q <= fe_sync[1];
  end
  assign core_rst_n = core_rst_q;

endmodule
