// =============================================================================
// RAVEN SoC - RV32I Register File
// 32 x 32-bit, two asynchronous read ports, one synchronous write port.
// x0 is hard-wired to zero. A write-through bypass returns the value being
// written in the same cycle, so the ID stage never reads a stale value from
// the WB stage (removes the WB->ID hazard).
// =============================================================================
module register_file (
  input  logic        clk,
  input  logic        rst_n,
  // read ports
  input  logic [4:0]  rs1_addr,
  input  logic [4:0]  rs2_addr,
  output logic [31:0] rs1_data,
  output logic [31:0] rs2_data,
  // write port
  input  logic        we,
  input  logic [4:0]  rd_addr,
  input  logic [31:0] rd_data
);

  logic [31:0] regs [1:31];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 1; i < 32; i++) regs[i] <= 32'd0;
    end else if (we && (rd_addr != 5'd0)) begin
      regs[rd_addr] <= rd_data;
    end
  end

  always_comb begin
    if (rs1_addr == 5'd0)                       rs1_data = 32'd0;
    else if (we && (rd_addr == rs1_addr))       rs1_data = rd_data;
    else                                        rs1_data = regs[rs1_addr];

    if (rs2_addr == 5'd0)                       rs2_data = 32'd0;
    else if (we && (rd_addr == rs2_addr))       rs2_data = rd_data;
    else                                        rs2_data = regs[rs2_addr];
  end

endmodule
