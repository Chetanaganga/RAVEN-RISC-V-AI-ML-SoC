// =============================================================================
// RAVEN SoC - Gate-level simulation testbench (post-synthesis netlist)
// Pins-only: the flattened netlist has no internal hierarchy, so the program
// is loaded through the boot port and the result is read from the
// test_done_o / test_pass_o pins (driven by SYS TEST_STATUS).
// Plusargs: +imem=<hex> [+dmem=<hex>] [+timeout=<cycles>] +name=<label>
// =============================================================================
`timescale 1ns/1ps
module tb_gls;

  logic        clk = 1'b0, rst_n = 1'b0, fetch_en = 1'b0;
  logic        prog_we = 1'b0, prog_sel = 1'b0;
  logic [8:0]  prog_addr = '0;
  logic [31:0] prog_wdata = '0;
  wire  [7:0]  gpio;
  wire         irq, acc_busy, test_done, test_pass;

  always #20 clk = ~clk;      // 25 MHz (functional only; no SDF back-annotation)

  raven_soc_top dut (
    .clk, .rst_n, .fetch_en, .prog_we, .prog_sel, .prog_addr, .prog_wdata,
    .gpio_o (gpio), .irq_o (irq), .acc_busy_o (acc_busy),
    .test_done_o (test_done), .test_pass_o (test_pass)
  );

  logic [31:0] imem_img [512];
  logic [31:0] dmem_img [256];
  string  imem_file, dmem_file, name;
  longint timeout, cyc;
  int     acc_busy_cycles = 0;

  always @(posedge clk) if (acc_busy === 1'b1) acc_busy_cycles++;

  task automatic load_word(input logic sel, input int addr, input logic [31:0] data);
    @(negedge clk);
    prog_we = 1'b1; prog_sel = sel; prog_addr = 9'(addr); prog_wdata = data;
    @(negedge clk);
    prog_we = 1'b0;
  endtask

  initial begin
    for (int i = 0; i < 512; i++) imem_img[i] = 32'h0000_0013;
    for (int i = 0; i < 256; i++) dmem_img[i] = 32'h0;
    if (!$value$plusargs("name=%s", name)) name = "gls";
    if (!$value$plusargs("timeout=%d", timeout)) timeout = 400000;
    if (!$value$plusargs("imem=%s", imem_file)) $fatal(1, "+imem required");
    $readmemh(imem_file, imem_img);
    if ($value$plusargs("dmem=%s", dmem_file)) $readmemh(dmem_file, dmem_img);

    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    repeat (4) @(posedge clk);
    // flop-based memories have no reset: every word is written before use
    for (int i = 0; i < 512; i++) load_word(1'b0, i, imem_img[i]);
    for (int i = 0; i < 256; i++) load_word(1'b1, i, dmem_img[i]);
    fetch_en = 1'b1;

    cyc = 0;
    while (test_done !== 1'b1 && cyc < timeout) begin
      @(posedge clk);
      cyc++;
    end
    repeat (2) @(posedge clk);
    $display("GLS RESULT %s %s cycles=%0d gpio=0x%02h acc_busy_cycles=%0d%s", name,
             (test_done === 1'b1 && test_pass === 1'b1) ? "PASS" : "FAIL", cyc, gpio,
             acc_busy_cycles, (test_done === 1'b1) ? "" : " (TIMEOUT)");
    $finish;
  end

endmodule
