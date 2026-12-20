// =============================================================================
// RAVEN - RISC-V Accelerated Vision and Neural network SoC : Top Level
//
//            +-------------------------------------------------------------+
//  prog_* -->| IMEM (2 KiB) <-- fetch --+                                   |
//            |                          |                                   |
//            |                    +-----------+  RSB   +----------------+   |
//            |                    | RV32I CPU |------->|  memory_bus    |   |
//            |                    | 5-stage   |<-------| decode + arb   |   |
//            |                    +-----------+        +----------------+   |
//            |                         ^ MEIP          |   |   |    |      |
//            |                    +---------+     DMEM(1K) ACC INTC SYS     |
//            |                    |  INTC   |<--irq------+   |      |       |
//            |                    +---------+    DMA <-------+      +--> gpio/test
//            +-------------------------------------------------------------+
// =============================================================================
module raven_soc_top
#(
  parameter int IMEM_DEPTH = 512,   // words (2 KiB)
  parameter int DMEM_DEPTH = 256,   // words (1 KiB)
  parameter int ACC_W      = 20     // systolic accumulator width
)(
  input  logic        clk,
  input  logic        rst_n,
  input  logic        fetch_en,       // 1 = release the CPU from reset
  // program-load interface (use while fetch_en = 0)
  input  logic        prog_we,
  input  logic        prog_sel,       // 0 = IMEM, 1 = DMEM
  input  logic [8:0]  prog_addr,      // word address (IMEM: 0-511, DMEM: 0-255)
  input  logic [31:0] prog_wdata,
  // status / debug outputs
  output logic [7:0]  gpio_o,
  output logic        irq_o,          // CPU external interrupt line (observability)
  output logic        acc_busy_o,
  output logic        test_done_o,
  output logic        test_pass_o
);

  localparam int IAW = $clog2(IMEM_DEPTH);
  localparam int DAW = $clog2(DMEM_DEPTH);

  // ---------------------------------------------------------------------------
  // Reset
  // ---------------------------------------------------------------------------
  logic sys_rst_n, core_rst_n;

  reset_controller u_rst (
    .clk        (clk),
    .ext_rst_n  (rst_n),
    .fetch_en   (fetch_en),
    .sys_rst_n  (sys_rst_n),
    .core_rst_n (core_rst_n)
  );

  // program loading is only accepted while the CPU is held in reset
  logic load_ok;
  assign load_ok = prog_we && !core_rst_n;

  // ---------------------------------------------------------------------------
  // CPU
  // ---------------------------------------------------------------------------
  logic [31:0] imem_addr, imem_rdata;
  logic        imem_err;
  logic        cpu_req, cpu_we, cpu_gnt, cpu_err;
  logic [3:0]  cpu_be;
  logic [31:0] cpu_addr, cpu_wdata, cpu_rdata;
  logic        ext_irq;

  /* verilator lint_off PINCONNECTEMPTY */
  riscv_core #(.RESET_PC(raven_pkg::IMEM_BASE)) u_cpu (
    .clk          (clk),
    .rst_n        (core_rst_n),
    .imem_addr    (imem_addr),
    .imem_rdata   (imem_rdata),
    .imem_err     (imem_err),
    .dbus_req     (cpu_req),
    .dbus_we      (cpu_we),
    .dbus_be      (cpu_be),
    .dbus_addr    (cpu_addr),
    .dbus_wdata   (cpu_wdata),
    .dbus_gnt     (cpu_gnt),
    .dbus_rdata   (cpu_rdata),
    .dbus_err     (cpu_err),
    .ext_irq      (ext_irq),
    .rvfi_valid   (),
    .rvfi_pc      (),
    .rvfi_instr   (),
    .rvfi_rd_we   (),
    .rvfi_rd      (),
    .rvfi_rd_data (),
    .trap_valid   (),
    .trap_cause_o ()
  );
  /* verilator lint_on PINCONNECTEMPTY */

  // ---------------------------------------------------------------------------
  // Instruction memory
  // ---------------------------------------------------------------------------
  instruction_memory #(.DEPTH(IMEM_DEPTH)) u_imem (
    .clk        (clk),
    .addr       (imem_addr - raven_pkg::IMEM_BASE),
    .rdata      (imem_rdata),
    .fault      (imem_err),
    .load_we    (load_ok && !prog_sel),
    .load_addr  (prog_addr[IAW-1:0]),
    .load_wdata (prog_wdata)
  );

  // ---------------------------------------------------------------------------
  // Interconnect
  // ---------------------------------------------------------------------------
  logic           dma_req, dma_we, dma_gnt, dma_err;
  logic [31:0]    dma_addr, dma_wdata, dma_rdata;
  logic           dmem_we;
  logic [3:0]     dmem_be;
  logic [DAW-1:0] dmem_addr;
  logic [31:0]    dmem_wdata, dmem_rdata;
  logic           acc_req, acc_we, intc_req, intc_we, sys_req, sys_we;
  logic [3:0]     acc_be, intc_be, sys_be;
  logic [7:0]     acc_addr, intc_addr, sys_addr;
  logic [31:0]    acc_wdata, acc_rdata, intc_wdata, intc_rdata, sys_wdata, sys_rdata;

  memory_bus #(.DMEM_DEPTH(DMEM_DEPTH)) u_bus (
    .cpu_req, .cpu_we, .cpu_be, .cpu_addr, .cpu_wdata, .cpu_gnt, .cpu_rdata, .cpu_err,
    .dma_req, .dma_we, .dma_addr, .dma_wdata, .dma_gnt, .dma_rdata, .dma_err,
    .dmem_we, .dmem_be, .dmem_addr, .dmem_wdata, .dmem_rdata,
    .acc_req, .acc_we, .acc_be, .acc_addr, .acc_wdata, .acc_rdata,
    .intc_req, .intc_we, .intc_be, .intc_addr, .intc_wdata, .intc_rdata,
    .sys_req, .sys_we, .sys_be, .sys_addr, .sys_wdata, .sys_rdata
  );

  data_memory #(.DEPTH(DMEM_DEPTH)) u_dmem (
    .clk        (clk),
    .we         (dmem_we),
    .be         (dmem_be),
    .addr       (dmem_addr),
    .wdata      (dmem_wdata),
    .rdata      (dmem_rdata),
    .load_we    (load_ok && prog_sel),
    .load_addr  (prog_addr[DAW-1:0]),
    .load_wdata (prog_wdata)
  );

  // ---------------------------------------------------------------------------
  // AI/ML accelerator
  // ---------------------------------------------------------------------------
  logic acc_irq, acc_busy;

  ai_accelerator #(.DIM(8), .ACC_W(ACC_W)) u_acc (
    .clk     (clk),
    .rst_n   (sys_rst_n),
    .s_req   (acc_req),
    .s_we    (acc_we),
    .s_be    (acc_be),
    .s_addr  (acc_addr),
    .s_wdata (acc_wdata),
    .s_rdata (acc_rdata),
    .m_req   (dma_req),
    .m_we    (dma_we),
    .m_addr  (dma_addr),
    .m_wdata (dma_wdata),
    .m_gnt   (dma_gnt),
    .m_rdata (dma_rdata),
    .m_err   (dma_err),
    .irq     (acc_irq),
    .busy    (acc_busy)
  );

  // ---------------------------------------------------------------------------
  // Interrupt controller and system registers
  // ---------------------------------------------------------------------------
  logic timer_irq;

  interrupt_controller #(.NSRC(3)) u_intc (
    .clk    (clk),
    .rst_n  (sys_rst_n),
    .req    (intc_req),
    .we     (intc_we),
    .be     (intc_be),
    .addr   (intc_addr),
    .wdata  (intc_wdata),
    .rdata  (intc_rdata),
    .hw_src ({timer_irq, acc_irq}),
    .irq_o  (ext_irq)
  );

  sys_regs u_sys (
    .clk         (clk),
    .rst_n       (sys_rst_n),
    .req         (sys_req),
    .we          (sys_we),
    .be          (sys_be),
    .addr        (sys_addr),
    .wdata       (sys_wdata),
    .rdata       (sys_rdata),
    .acc_busy    (acc_busy),
    .cpu_irq     (ext_irq),
    .gpio_o      (gpio_o),
    .timer_irq   (timer_irq),
    .test_done_o (test_done_o),
    .test_pass_o (test_pass_o)
  );

  assign irq_o      = ext_irq;
  assign acc_busy_o = acc_busy;

endmodule
