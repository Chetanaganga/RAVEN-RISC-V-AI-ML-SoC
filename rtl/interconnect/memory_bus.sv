// =============================================================================
// RAVEN SoC - Memory Bus / Interconnect ("RAVEN Simple Bus", RSB)
//
// A custom single-cycle request/grant bus (NOT AXI/AHB/APB/Wishbone):
//   master drives req/we/be/addr/wdata; the bus returns gnt, rdata, err in
//   the same cycle. A transfer completes on a clock edge where req && gnt.
//   err is returned together with gnt for unmapped addresses.
//
// Masters : M0 = CPU data port, M1 = accelerator DMA (DMEM only)
// Slaves  : DMEM, accelerator CSRs, interrupt controller, system registers
// Arbitration for DMEM: fixed priority, DMA > CPU. The CPU pipeline freezes
// while it is not granted. Peripheral accesses by the CPU are never blocked.
// =============================================================================
module memory_bus
#(
  parameter int DMEM_DEPTH = 256
)(
  // M0: CPU
  input  logic        cpu_req,
  input  logic        cpu_we,
  input  logic [3:0]  cpu_be,
  input  logic [31:0] cpu_addr,
  input  logic [31:0] cpu_wdata,
  output logic        cpu_gnt,
  output logic [31:0] cpu_rdata,
  output logic        cpu_err,
  // M1: accelerator DMA
  input  logic        dma_req,
  input  logic        dma_we,
  input  logic [31:0] dma_addr,
  input  logic [31:0] dma_wdata,
  output logic        dma_gnt,
  output logic [31:0] dma_rdata,
  output logic        dma_err,
  // S: data memory
  output logic                          dmem_we,
  output logic [3:0]                    dmem_be,
  output logic [$clog2(DMEM_DEPTH)-1:0] dmem_addr,
  output logic [31:0]                   dmem_wdata,
  input  logic [31:0]                   dmem_rdata,
  // S: accelerator CSRs
  output logic        acc_req,
  output logic        acc_we,
  output logic [3:0]  acc_be,
  output logic [7:0]  acc_addr,
  output logic [31:0] acc_wdata,
  input  logic [31:0] acc_rdata,
  // S: interrupt controller
  output logic        intc_req,
  output logic        intc_we,
  output logic [3:0]  intc_be,
  output logic [7:0]  intc_addr,
  output logic [31:0] intc_wdata,
  input  logic [31:0] intc_rdata,
  // S: system / debug registers
  output logic        sys_req,
  output logic        sys_we,
  output logic [3:0]  sys_be,
  output logic [7:0]  sys_addr,
  output logic [31:0] sys_wdata,
  input  logic [31:0] sys_rdata
);

  localparam int DAW = $clog2(DMEM_DEPTH);   // word-address width
  localparam int DBW = DAW + 2;              // byte-address width

  // ---------------------------------------------------------------------------
  // Address decode (256-byte register windows at each peripheral base)
  // ---------------------------------------------------------------------------
  function automatic logic is_dmem(input logic [31:0] a);
    is_dmem = (a[31:DBW] == raven_pkg::DMEM_BASE[31:DBW]);
  endfunction

  logic cpu_dmem, cpu_acc, cpu_intc, cpu_sys, cpu_hit;
  assign cpu_dmem = is_dmem(cpu_addr);
  assign cpu_acc  = (cpu_addr[31:8] == raven_pkg::ACC_BASE[31:8]);
  assign cpu_intc = (cpu_addr[31:8] == raven_pkg::INTC_BASE[31:8]);
  assign cpu_sys  = (cpu_addr[31:8] == raven_pkg::SYS_BASE[31:8]);
  assign cpu_hit  = cpu_dmem || cpu_acc || cpu_intc || cpu_sys;

  logic dma_dmem;
  assign dma_dmem = is_dmem(dma_addr);

  // ---------------------------------------------------------------------------
  // DMEM arbitration: DMA has priority
  // ---------------------------------------------------------------------------
  logic dma_owns, cpu_owns;
  assign dma_owns = dma_req && dma_dmem;
  assign cpu_owns = cpu_req && cpu_dmem && !dma_owns;

  assign dma_gnt   = dma_req;                       // always granted (or error)
  assign dma_err   = dma_req && !dma_dmem;
  assign dma_rdata = dmem_rdata;

  assign cpu_gnt   = !(cpu_req && cpu_dmem && dma_owns);
  assign cpu_err   = cpu_req && !cpu_hit;

  always_comb begin
    if (dma_owns) begin
      dmem_we    = dma_we;
      dmem_be    = 4'b1111;
      dmem_addr  = dma_addr[DBW-1:2];
      dmem_wdata = dma_wdata;
    end else begin
      dmem_we    = cpu_owns && cpu_we;
      dmem_be    = cpu_be;
      dmem_addr  = cpu_addr[DBW-1:2];
      dmem_wdata = cpu_wdata;
    end
  end

  // ---------------------------------------------------------------------------
  // Peripheral slave ports (CPU only)
  // ---------------------------------------------------------------------------
  assign acc_req   = cpu_req && cpu_acc;
  assign intc_req  = cpu_req && cpu_intc;
  assign sys_req   = cpu_req && cpu_sys;

  assign acc_we    = cpu_we;  assign intc_we    = cpu_we;  assign sys_we    = cpu_we;
  assign acc_be    = cpu_be;  assign intc_be    = cpu_be;  assign sys_be    = cpu_be;
  assign acc_addr  = cpu_addr[7:0];
  assign intc_addr = cpu_addr[7:0];
  assign sys_addr  = cpu_addr[7:0];
  assign acc_wdata = cpu_wdata; assign intc_wdata = cpu_wdata; assign sys_wdata = cpu_wdata;

  always_comb begin
    if (cpu_dmem)      cpu_rdata = dmem_rdata;
    else if (cpu_acc)  cpu_rdata = acc_rdata;
    else if (cpu_intc) cpu_rdata = intc_rdata;
    else if (cpu_sys)  cpu_rdata = sys_rdata;
    else               cpu_rdata = 32'd0;
  end

endmodule
