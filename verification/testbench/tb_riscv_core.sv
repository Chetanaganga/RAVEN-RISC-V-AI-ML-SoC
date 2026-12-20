// =============================================================================
// RAVEN SoC - Standalone RV32I core testbench (trace based)
//
// DUT: riscv_core with behavioural instruction/data memories.
// * +prog=<hex>        program image ($readmemh, word per line) at 0x0
// * +trace=<file>      retirement trace output  "pc instr rd value"
// * +stores=<file>     data-store trace output  "addr be data"
// * +stall_pct=<0..90> probability (%) that a data request is NOT granted in
//                      a given cycle (exercises the pipeline freeze logic)
// * +seed=<n>          random seed for stall injection
// Simulation ends when the halt loop (jal x0,0 = 0x0000006f) retires.
// The trace is compared against the Python ISS by verification/regression.
// =============================================================================
`timescale 1ns/1ps
module tb_riscv_core;

  localparam int IMEM_WORDS = 4096;
  localparam int DMEM_WORDS = 256;
  localparam logic [31:0] DMEM_BASE = 32'h0001_0000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  // DUT ports
  logic [31:0] imem_addr, imem_rdata;
  logic        imem_err;
  logic        dbus_req, dbus_we, dbus_gnt, dbus_err;
  logic [3:0]  dbus_be;
  logic [31:0] dbus_addr, dbus_wdata, dbus_rdata;
  logic        rvfi_valid, rvfi_rd_we, trap_valid;
  logic [31:0] rvfi_pc, rvfi_instr, rvfi_rd_data, trap_cause;
  logic [4:0]  rvfi_rd;

  riscv_core dut (
    .clk, .rst_n,
    .imem_addr, .imem_rdata, .imem_err,
    .dbus_req, .dbus_we, .dbus_be, .dbus_addr, .dbus_wdata, .dbus_gnt, .dbus_rdata, .dbus_err,
    .ext_irq (1'b0),
    .rvfi_valid, .rvfi_pc, .rvfi_instr, .rvfi_rd_we, .rvfi_rd, .rvfi_rd_data,
    .trap_valid, .trap_cause_o (trap_cause)
  );

  // ---------------------------------------------------------------------------
  // memories
  // ---------------------------------------------------------------------------
  logic [31:0] imem [IMEM_WORDS];
  logic [31:0] dmem [DMEM_WORDS];

  assign imem_err   = (imem_addr >= IMEM_WORDS*4);
  assign imem_rdata = imem_err ? 32'h0000_0013 : imem[imem_addr[31:2]];

  logic in_dmem;
  logic [7:0] widx;
  assign in_dmem    = (dbus_addr >= DMEM_BASE) && (dbus_addr < DMEM_BASE + DMEM_WORDS*4);
  assign widx       = dbus_addr[9:2];
  assign dbus_err   = dbus_req && !in_dmem;
  assign dbus_rdata = in_dmem ? dmem[widx] : 32'd0;

  int stall_pct = 0;
  int seed = 1;
  logic gnt_q;
  always @(posedge clk) gnt_q <= ($urandom % 100) >= stall_pct;
  assign dbus_gnt = gnt_q;

  integer ftrace, fstores;
  int n_retired = 0, n_stores = 0, n_freeze = 0;

  always @(posedge clk) begin
    if (rst_n && dbus_req && dbus_gnt && dbus_we && in_dmem) begin
      for (int b = 0; b < 4; b++)
        if (dbus_be[b]) dmem[widx][b*8 +: 8] <= dbus_wdata[b*8 +: 8];
      $fdisplay(fstores, "%08x %1x %08x", dbus_addr, dbus_be, dbus_wdata);
      n_stores++;
    end
    if (rst_n && dbus_req && !dbus_gnt) n_freeze++;
  end

  // ---------------------------------------------------------------------------
  // trace + termination
  // ---------------------------------------------------------------------------
  string prog_file, trace_file, stores_file;
  longint cycles = 0;

  always @(posedge clk) begin
    if (rst_n) begin
      cycles <= cycles + 1;
      if (trap_valid) begin
        $display("[tb_riscv_core] ERROR: unexpected trap cause=%0d", trap_cause);
        $fatal(1);
      end
      if (rvfi_valid) begin
        n_retired++;
        $fdisplay(ftrace, "%08x %08x %02d %08x", rvfi_pc, rvfi_instr,
                  rvfi_rd_we ? rvfi_rd : 5'd0, rvfi_rd_we ? rvfi_rd_data : 32'd0);
        if (rvfi_instr == 32'h0000_006F) begin
          $display("[tb_riscv_core] HALT reached: retired=%0d cycles=%0d CPI=%0.3f stores=%0d freeze_cycles=%0d",
                   n_retired, cycles, real'(cycles) / real'(n_retired), n_stores, n_freeze);
          $fclose(ftrace); $fclose(fstores);
          $finish;
        end
      end
      if (cycles > 200000) begin
        $display("[tb_riscv_core] ERROR: timeout");
        $fatal(1);
      end
    end
  end

  initial begin
    if (!$value$plusargs("prog=%s", prog_file))     prog_file   = "prog.hex";
    if (!$value$plusargs("trace=%s", trace_file))   trace_file  = "rtl_trace.txt";
    if (!$value$plusargs("stores=%s", stores_file)) stores_file = "rtl_stores.txt";
    void'($value$plusargs("stall_pct=%d", stall_pct));
    void'($value$plusargs("seed=%d", seed));
    void'($urandom(seed));
    for (int i = 0; i < IMEM_WORDS; i++) imem[i] = 32'h0000_0013;
    for (int i = 0; i < DMEM_WORDS; i++) dmem[i] = 32'd0;
    $readmemh(prog_file, imem);
    ftrace  = $fopen(trace_file, "w");
    fstores = $fopen(stores_file, "w");
    if ($test$plusargs("vcd")) begin
      $dumpfile("tb_riscv_core.vcd");
      $dumpvars(0, tb_riscv_core);
    end
    repeat (3) @(posedge clk);
    rst_n = 1'b1;
  end

endmodule
