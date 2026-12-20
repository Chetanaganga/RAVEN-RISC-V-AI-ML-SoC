// =============================================================================
// RAVEN SoC - Instruction Memory
// DEPTH x 32-bit, implemented with standard-cell flip-flops (no SRAM macro is
// used so the design stays portable across open PDKs - see docs/limitations.md).
//   * Port A: asynchronous read for the CPU fetch stage.
//   * Port B: synchronous word write used by the external program-load
//             (boot) interface while the CPU is held in reset.
// Fetches outside the implemented range return an access-fault flag.
// =============================================================================
module instruction_memory #(
  parameter int DEPTH = 256                      // words (256 -> 1 KiB)
)(
  input  logic                     clk,
  // fetch port
  input  logic [31:0]              addr,         // byte address (offset from IMEM_BASE)
  output logic [31:0]              rdata,
  output logic                     fault,
  // program-load port
  input  logic                     load_we,
  input  logic [$clog2(DEPTH)-1:0] load_addr,    // word address
  input  logic [31:0]              load_wdata
);

  localparam int AW = $clog2(DEPTH);

  logic [31:0] mem [DEPTH];

  always_ff @(posedge clk) begin
    if (load_we) mem[load_addr] <= load_wdata;
  end

  logic in_range;
  assign in_range = (addr[31:AW+2] == '0);
  assign fault    = !in_range;
  assign rdata    = in_range ? mem[addr[AW+1:2]] : 32'h0000_0013;

endmodule
