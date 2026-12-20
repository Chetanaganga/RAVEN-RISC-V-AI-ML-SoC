// =============================================================================
// RAVEN SoC - Interrupt Controller
// Level-sensitive aggregation of NSRC sources into the CPU machine external
// interrupt (mip.MEIP). Sources must be cleared at the originating peripheral.
//   source 0 : accelerator DONE    source 1 : system timer
//   source 2 : software interrupt (SWI register below)
// Registers (offsets from INTC_BASE):
//   0x00 PENDING (RO)  raw source levels
//   0x04 ENABLE  (RW)  per-source enable mask
//   0x08 SWI     (RW)  [0] software interrupt request (drives source 2)
//   0x0C ACTIVE  (RO)  PENDING & ENABLE
// =============================================================================
module interrupt_controller #(
  parameter int NSRC = 3
)(
  input  logic            clk,
  input  logic            rst_n,
  input  logic            req,
  input  logic            we,
  input  logic [3:0]      be,
  input  logic [7:0]      addr,
  input  logic [31:0]     wdata,
  output logic [31:0]     rdata,
  input  logic [NSRC-2:0] hw_src,     // hardware sources 0..NSRC-2
  output logic            irq_o
);

  logic [NSRC-1:0] enable, pending, active;
  logic            swi;

  assign pending = {swi, hw_src};
  assign active  = pending & enable;
  assign irq_o   = |active;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      enable <= '0;
      swi    <= 1'b0;
    end else if (req && we && be[0]) begin
      case (addr)
        8'h04:   enable <= wdata[NSRC-1:0];
        8'h08:   swi    <= wdata[0];
        default: ;
      endcase
    end
  end

  always_comb begin
    case (addr)
      8'h00:   rdata = 32'(pending);
      8'h04:   rdata = 32'(enable);
      8'h08:   rdata = {31'd0, swi};
      8'h0C:   rdata = 32'(active);
      default: rdata = 32'd0;
    endcase
  end

endmodule
