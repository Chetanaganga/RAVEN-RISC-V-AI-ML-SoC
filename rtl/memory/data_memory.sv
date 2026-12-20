// =============================================================================
// RAVEN SoC - Data Memory
// DEPTH x 32-bit single-port RAM with byte enables, flip-flop based.
// Asynchronous read, synchronous write. Access arbitration between the CPU
// and the accelerator DMA is done in memory_bus. A second synchronous write
// port is provided for the external program-load interface (.data preload).
// =============================================================================
module data_memory #(
  parameter int DEPTH = 256                      // words (256 -> 1 KiB)
)(
  input  logic                     clk,
  input  logic                     we,
  input  logic [3:0]               be,
  input  logic [$clog2(DEPTH)-1:0] addr,         // word address
  input  logic [31:0]              wdata,
  output logic [31:0]              rdata,
  // program-load port (word writes)
  input  logic                     load_we,
  input  logic [$clog2(DEPTH)-1:0] load_addr,
  input  logic [31:0]              load_wdata
);

  logic [31:0] mem [DEPTH];

  always_ff @(posedge clk) begin
    if (load_we) begin
      mem[load_addr] <= load_wdata;
    end else if (we) begin
      if (be[0]) mem[addr][7:0]   <= wdata[7:0];
      if (be[1]) mem[addr][15:8]  <= wdata[15:8];
      if (be[2]) mem[addr][23:16] <= wdata[23:16];
      if (be[3]) mem[addr][31:24] <= wdata[31:24];
    end
  end

  assign rdata = mem[addr];

endmodule
