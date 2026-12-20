// =============================================================================
// RAVEN SoC - Standalone accelerator testbench (NumPy golden vectors)
//
// DUT: ai_accelerator. A behavioural 1 KiB data memory at 0x10000 serves the
// DMA port (with optional random wait states), CSRs are driven through the
// RSB slave port exactly as the CPU would.
// Plusargs: +vectors=<file> +stall_pct=<n> +seed=<n> +perf=<file> +vcd=<file>
// Each vector: configure, START, wait for !busy, check STATUS (DONE / ERR)
// and compare the full 64-word C region (incl. untouched sentinels).
// =============================================================================
`timescale 1ns/1ps
module tb_ai_accelerator #(parameter int ACC_W = 20);   // 20 = optimised, 32 = baseline

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;

  // CSR port
  logic        s_req = 0, s_we = 0;
  logic [3:0]  s_be = 4'hF;
  logic [7:0]  s_addr = 0;
  logic [31:0] s_wdata = 0, s_rdata;
  // DMA port
  logic        m_req, m_we, m_gnt, m_err;
  logic [31:0] m_addr, m_wdata, m_rdata;
  logic        irq, busy;

  ai_accelerator #(.DIM(8), .ACC_W(ACC_W)) dut (
    .clk, .rst_n,
    .s_req, .s_we, .s_be, .s_addr, .s_wdata, .s_rdata,
    .m_req, .m_we, .m_addr, .m_wdata, .m_gnt, .m_rdata, .m_err,
    .irq, .busy
  );

  // ---------------------------------------------------------------------------
  // behavioural DMEM (256 words @ 0x10000) with random grant
  // ---------------------------------------------------------------------------
  logic [31:0] mem [256];
  logic        in_range;
  int          stall_pct = 0, seed = 1;
  logic        gnt_q = 1'b1;

  assign in_range = (m_addr >= 32'h1_0000) && (m_addr < 32'h1_0400);
  assign m_gnt    = gnt_q;
  assign m_err    = m_req && !in_range;
  assign m_rdata  = in_range ? mem[m_addr[9:2]] : 32'hBAD0_BAD0;

  always @(posedge clk) begin
    gnt_q <= ($urandom % 100) >= stall_pct;
    if (m_req && m_gnt && m_we && in_range) mem[m_addr[9:2]] <= m_wdata;
  end

  // ---------------------------------------------------------------------------
  // CSR access tasks
  // ---------------------------------------------------------------------------
  task automatic csr_write(input logic [7:0] a, input logic [31:0] d);
    @(negedge clk); s_req = 1; s_we = 1; s_addr = a; s_wdata = d;
    @(negedge clk); s_req = 0; s_we = 0;
  endtask

  task automatic csr_read(input logic [7:0] a, output logic [31:0] d);
    @(negedge clk); s_req = 1; s_we = 0; s_addr = a;
    #1 d = s_rdata;
    @(negedge clk); s_req = 0;
  endtask

  // ---------------------------------------------------------------------------
  // main
  // ---------------------------------------------------------------------------
  string vec_file, perf_file;
  integer fv, fp, r;
  int n_tests = 0, n_fail = 0, n_err_tests = 0, n_int8 = 0, n_relu = 0, n_bias = 0;
  int shape_hit [1:8][1:8][1:8];
  logic [31:0] id, cfg [13], win [40], exp_c [64], st, cyc, irqst;

  initial begin
    if (!$value$plusargs("vectors=%s", vec_file)) vec_file = "accel_vectors.txt";
    void'($value$plusargs("stall_pct=%d", stall_pct));
    void'($value$plusargs("seed=%d", seed));
    void'($urandom(seed));
    if ($test$plusargs("vcd")) begin
      $dumpfile("tb_ai_accelerator.vcd");
      $dumpvars(0, tb_ai_accelerator);
    end
    for (int a = 1; a <= 8; a++) for (int b = 1; b <= 8; b++) for (int c = 1; c <= 8; c++)
      shape_hit[a][b][c] = 0;
    fv = $fopen(vec_file, "r");
    if (fv == 0) $fatal(1, "cannot open %s", vec_file);
    fp = 0;
    if ($value$plusargs("perf=%s", perf_file)) fp = $fopen(perf_file, "w");

    repeat (3) @(posedge clk);
    rst_n = 1;

    csr_read(8'h28, id);
    if (id !== 32'h5241_4E41) begin
      $display("FAIL: accelerator ID = %h", id); n_fail++;
    end

    while (!$feof(fv)) begin
      r = $fscanf(fv, "%h", cfg[0]);
      if (r != 1) break;
      for (int i = 1; i < 13; i++) r = $fscanf(fv, "%h", cfg[i]);
      for (int i = 0; i < 40; i++) r = $fscanf(fv, "%h", win[i]);
      for (int i = 0; i < 64; i++) r = $fscanf(fv, "%h", exp_c[i]);
      run_one();
    end

    $display("==================================================================");
    $display("ACCEL RESULT %s : %0d tests, %0d failures (stall_pct=%0d, ACC_W=%0d)",
             (n_fail == 0) ? "PASS" : "FAIL", n_tests, n_fail, stall_pct, ACC_W);
    begin
      int hit = 0;
      for (int a = 1; a <= 8; a++) for (int b = 1; b <= 8; b++) for (int c = 1; c <= 8; c++)
        if (shape_hit[a][b][c] > 0) hit++;
      $display("COVERAGE shapes(MxKxN) %0d/512  int8=%0d relu=%0d bias=%0d error_cases=%0d",
               hit, n_int8, n_relu, n_bias, n_err_tests);
    end
    $display("==================================================================");
    if (fp) $fclose(fp);
    $finish;
  end

  task automatic run_one();
    logic [31:0] ctrl;
    logic ok;
    int timeout;
    n_tests++;
    // memory image: inputs + sentinel C region
    for (int i = 0; i < 256; i++) mem[i] = 32'h0;
    for (int i = 0; i < 40; i++) mem[i] = win[i];
    for (int i = 0; i < 64; i++) mem[64 + i] = 32'hC0DE_0000 | i;

    csr_write(8'h08, cfg[8]);                     // A
    csr_write(8'h0C, cfg[9]);                     // B
    csr_write(8'h10, cfg[10]);                    // C
    csr_write(8'h14, cfg[11]);                    // bias
    csr_write(8'h18, {12'd0, cfg[3][3:0], 4'd0, cfg[2][3:0], 4'd0, cfg[1][3:0]});
    csr_write(8'h1C, cfg[7]);
    ctrl = {27'd0, 1'b1, cfg[6][0], cfg[5][0], cfg[4][0], 1'b1};   // IRQ_EN + mode + START
    csr_write(8'h00, ctrl);

    timeout = 0;
    while (busy && timeout < 5000) begin @(posedge clk); timeout++; end
    csr_read(8'h04, st);
    csr_read(8'h24, cyc);
    csr_read(8'h20, irqst);

    ok = 1;
    if (timeout >= 5000) begin ok = 0; $display("  timeout"); end
    if (cfg[12][0]) begin
      if (st !== 32'h6) begin ok = 0; $display("  expected ERR status, got %h", st); end
      n_err_tests++;
    end else begin
      if (st !== 32'h2) begin ok = 0; $display("  expected DONE status, got %h", st); end
    end
    if (irqst !== 32'h1 || irq !== 1'b1) begin ok = 0; $display("  irq not raised"); end
    for (int i = 0; i < 64; i++)
      if (mem[64 + i] !== exp_c[i]) begin
        if (ok) $display("  C[%0d] = %h expected %h", i, mem[64 + i], exp_c[i]);
        ok = 0;
      end
    if (!ok) begin
      n_fail++;
      $display("FAIL vector %0d (m=%0d k=%0d n=%0d relu=%0d bias=%0d int8=%0d shift=%0d)",
               cfg[0], cfg[1], cfg[2], cfg[3], cfg[4], cfg[5], cfg[6], cfg[7]);
    end
    if (!cfg[12][0]) begin
      shape_hit[cfg[1]][cfg[2]][cfg[3]]++;
      if (cfg[6][0]) n_int8++;
      if (cfg[4][0]) n_relu++;
      if (cfg[5][0]) n_bias++;
      if (fp) $fdisplay(fp, "%0d %0d %0d %0d %0d %0d", cfg[1], cfg[2], cfg[3], cfg[5][0], cfg[6][0], cyc);
    end
    // clear DONE/ERR and IRQ (W1C)
    csr_write(8'h04, 32'h6);
    csr_write(8'h20, 32'h1);
  endtask

endmodule
