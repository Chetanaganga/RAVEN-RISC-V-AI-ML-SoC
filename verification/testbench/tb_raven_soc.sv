// =============================================================================
// RAVEN SoC - Top-level testbench
//
// Loads a program through the SoC program-load port (exactly as on silicon),
// releases fetch_en and waits for the firmware to write SYS TEST_STATUS.
//
// Plusargs:
//   +imem=<hex> +dmem=<hex>     program / initialised data images (1 word/line)
//   +timeout=<cycles>            default 2,000,000
//   +dump=<file> +dump_base=<byte addr> +dump_words=<n>   DMEM dump at the end
//   +cov=<file>                  append functional-coverage counters (key=value)
//   +vcd=<file>                  waveform dump
//   +name=<test name>            label used in the log
// Result line: "RESULT <name> PASS|FAIL ..." (parsed by the regression script)
// =============================================================================
`timescale 1ns/1ps
module tb_raven_soc;

  localparam int IMEM_WORDS = 512;
  localparam int DMEM_WORDS = 256;

  logic        clk = 1'b0;
  logic        rst_n = 1'b0;
  logic        fetch_en = 1'b0;
  logic        prog_we = 1'b0, prog_sel = 1'b0;
  logic [8:0]  prog_addr = '0;
  logic [31:0] prog_wdata = '0;
  logic [7:0]  gpio;
  logic        irq, acc_busy, test_done, test_pass;

  always #5 clk = ~clk;   // 100 MHz nominal simulation clock

  raven_soc_top dut (
    .clk, .rst_n, .fetch_en,
    .prog_we, .prog_sel, .prog_addr, .prog_wdata,
    .gpio_o (gpio), .irq_o (irq), .acc_busy_o (acc_busy),
    .test_done_o (test_done), .test_pass_o (test_pass)
  );

  // ---------------------------------------------------------------------------
  // assertions
  // ---------------------------------------------------------------------------
  int assert_errors;
  raven_assertions u_assert (
    .clk          (clk),
    .rst_n        (dut.core_rst_n),
    .pc_f         (dut.u_cpu.pc_f),
    .dbus_req     (dut.u_cpu.dbus_req),
    .dbus_gnt     (dut.u_cpu.dbus_gnt),
    .dbus_we      (dut.u_cpu.dbus_we),
    .dbus_addr    (dut.u_cpu.dbus_addr),
    .dbus_wdata   (dut.u_cpu.dbus_wdata),
    .dbus_be      (dut.u_cpu.dbus_be),
    .load_use     (dut.u_cpu.load_use),
    .ex_redirect  (dut.u_cpu.ex_redirect),
    .trap_take    (dut.u_cpu.trap_take),
    .mret_take    (dut.u_cpu.mret_take),
    .freeze       (dut.u_cpu.freeze),
    .rf_x0_probe  ((dut.u_cpu.d_rs1 == 5'd0) ? dut.u_cpu.d_rs1_val : 32'd0),
    .dma_req      (dut.dma_req),
    .dma_addr     (dut.dma_addr),
    .cpu_dmem_sel (dut.u_bus.cpu_dmem),
    .acc_busy     (dut.acc_busy),
    .sa_en        (dut.u_acc.sa_en),
    .sa_clr       (dut.u_acc.sa_clr),
    .acc_start    (dut.u_acc.start),
    .acc_state    (dut.u_acc.u_ctrl.state),
    .errors       (assert_errors)
  );

  // ---------------------------------------------------------------------------
  // functional coverage counters
  // ---------------------------------------------------------------------------
  longint cyc = 0;
  int cov_retired = 0, cov_load_use = 0, cov_ex_redirect = 0, cov_freeze = 0;
  int cov_fwd_mem_a = 0, cov_fwd_wb_a = 0, cov_fwd_mem_b = 0, cov_fwd_wb_b = 0;
  int cov_irq = 0, cov_exc = 0, cov_mret = 0;
  int cov_acc_ops = 0, cov_acc_int8 = 0, cov_acc_relu = 0, cov_acc_bias = 0, cov_acc_err = 0;
  int cov_dma_reads = 0, cov_dma_writes = 0, cov_acc_busy_cycles = 0;
  int cov_op[11];           // retired per instruction class
  int cov_cause[16];        // exceptions per mcause

  function automatic int opclass(input logic [31:0] ins);
    case (ins[6:0])
      7'b0110111: return 0;   // LUI
      7'b0010111: return 1;   // AUIPC
      7'b1101111: return 2;   // JAL
      7'b1100111: return 3;   // JALR
      7'b1100011: return 4;   // BRANCH
      7'b0000011: return 5;   // LOAD
      7'b0100011: return 6;   // STORE
      7'b0010011: return 7;   // OP-IMM
      7'b0110011: return 8;   // OP
      7'b1110011: return 9;   // SYSTEM
      default:    return 10;  // FENCE / other
    endcase
  endfunction

  // stack-overflow monitor: every sp-relative (base register x2) data access
  // must stay at or above +stack_limit=<hex> (the firmware's __bss_end symbol)
  logic [31:0] stack_limit = 32'd0;
  int          stack_errors = 0;
  always @(posedge clk) if (dut.core_rst_n && dut.u_cpu.dbus_req && dut.u_cpu.dbus_gnt &&
                            dut.u_cpu.m_instr[19:15] == 5'd2 && dut.u_cpu.dbus_addr < stack_limit) begin
    stack_errors++;
    $display("[STACK] %0t: sp-relative access to 0x%08h below limit 0x%08h (pc=0x%08h)", $time,
             dut.u_cpu.dbus_addr, stack_limit, dut.u_cpu.m_pc);
  end

  always @(posedge clk) if (dut.core_rst_n) begin
    cyc <= cyc + 1;
    if (dut.u_cpu.rvfi_valid) begin
      cov_retired++;
      cov_op[opclass(dut.u_cpu.rvfi_instr)]++;
    end
    if (dut.u_cpu.load_use && !dut.u_cpu.freeze)          cov_load_use++;
    if (dut.u_cpu.ex_redirect && !dut.u_cpu.freeze)       cov_ex_redirect++;
    if (dut.u_cpu.freeze)                                 cov_freeze++;
    if (dut.u_cpu.e_valid && !dut.u_cpu.freeze) begin
      if (dut.u_cpu.fwd_a == 2'b10) cov_fwd_mem_a++;
      if (dut.u_cpu.fwd_a == 2'b01) cov_fwd_wb_a++;
      if (dut.u_cpu.fwd_b == 2'b10) cov_fwd_mem_b++;
      if (dut.u_cpu.fwd_b == 2'b01) cov_fwd_wb_b++;
    end
    if (dut.u_cpu.irq_take)                               cov_irq++;
    if (dut.u_cpu.exc_take) begin
      cov_exc++;
      cov_cause[dut.u_cpu.exc_cause[3:0]]++;
    end
    if (dut.u_cpu.mret_take)                              cov_mret++;
    if (dut.u_acc.start) begin
      cov_acc_ops++;
      if (dut.u_acc.cfg_int8) cov_acc_int8++;
      if (dut.u_acc.cfg_relu) cov_acc_relu++;
      if (dut.u_acc.cfg_bias) cov_acc_bias++;
    end
    if (dut.u_acc.op_done && dut.u_acc.op_err)            cov_acc_err++;
    if (dut.dma_req && dut.dma_gnt && !dut.dma_err) begin
      if (dut.dma_we) cov_dma_writes++; else cov_dma_reads++;
    end
    if (acc_busy) cov_acc_busy_cycles++;
  end

  // ---------------------------------------------------------------------------
  // stimulus
  // ---------------------------------------------------------------------------
  logic [31:0] imem_img [IMEM_WORDS];
  logic [31:0] dmem_img [DMEM_WORDS];
  string  imem_file, dmem_file, dump_file, cov_file, vcd_file, name;
  longint timeout;
  int     dump_base, dump_words;

  task automatic load_word(input logic sel, input int addr, input logic [31:0] data);
    @(negedge clk);
    prog_we = 1'b1; prog_sel = sel; prog_addr = 9'(addr); prog_wdata = data;
    @(negedge clk);
    prog_we = 1'b0;
  endtask

  initial begin
    for (int i = 0; i < IMEM_WORDS; i++) imem_img[i] = 32'h0000_0013;
    for (int i = 0; i < DMEM_WORDS; i++) dmem_img[i] = 32'h0000_0000;
    for (int i = 0; i < 11; i++) cov_op[i] = 0;
    for (int i = 0; i < 16; i++) cov_cause[i] = 0;
    if (!$value$plusargs("name=%s", name)) name = "unnamed";
    void'($value$plusargs("stack_limit=%h", stack_limit));
    if (!$value$plusargs("timeout=%d", timeout)) timeout = 2000000;
    if ($value$plusargs("imem=%s", imem_file)) $readmemh(imem_file, imem_img);
    else $fatal(1, "+imem=<file> is required");
    if ($value$plusargs("dmem=%s", dmem_file)) $readmemh(dmem_file, dmem_img);
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, tb_raven_soc);
    end

    // reset, then load the program through the boot port with the CPU held
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    repeat (4) @(posedge clk);
    for (int i = 0; i < IMEM_WORDS; i++) load_word(1'b0, i, imem_img[i]);
    for (int i = 0; i < DMEM_WORDS; i++) load_word(1'b1, i, dmem_img[i]);
    fetch_en = 1'b1;

    // run
    fork
      begin
        wait (test_done === 1'b1);
      end
      begin
        wait (dut.core_rst_n === 1'b1);
        while (cyc < timeout) @(posedge clk);
      end
    join_any
    repeat (2) @(posedge clk);
    finish_test();
  end

  task automatic finish_test();
    integer fd;
    logic   pass;
    pass = (test_done === 1'b1) && (test_pass === 1'b1) && (assert_errors == 0) && (stack_errors == 0);
    $display("------------------------------------------------------------------");
    $display("RESULT %s %s status=0x%08h cycles=%0d instret=%0d CPI=%0.3f assert_errors=%0d stack_errors=%0d%s",
             name, pass ? "PASS" : "FAIL", dut.u_sys.test_status, cyc, cov_retired,
             (cov_retired > 0) ? real'(cyc) / real'(cov_retired) : 0.0, assert_errors, stack_errors,
             (test_done === 1'b1) ? "" : " (TIMEOUT)");
    $display("  pipeline: load_use=%0d redirects=%0d freeze=%0d fwd[a:mem=%0d wb=%0d b:mem=%0d wb=%0d]",
             cov_load_use, cov_ex_redirect, cov_freeze, cov_fwd_mem_a, cov_fwd_wb_a,
             cov_fwd_mem_b, cov_fwd_wb_b);
    $display("  traps: irq=%0d exc=%0d mret=%0d | accel: ops=%0d int8=%0d relu=%0d bias=%0d err=%0d dma_rd=%0d dma_wr=%0d busy_cycles=%0d",
             cov_irq, cov_exc, cov_mret, cov_acc_ops, cov_acc_int8, cov_acc_relu, cov_acc_bias,
             cov_acc_err, cov_dma_reads, cov_dma_writes, cov_acc_busy_cycles);
    $display("------------------------------------------------------------------");

    if ($value$plusargs("dump=%s", dump_file)) begin
      if (!$value$plusargs("dump_base=%h", dump_base)) dump_base = 32'h0001_0000;
      if (!$value$plusargs("dump_words=%d", dump_words)) dump_words = DMEM_WORDS;
      fd = $fopen(dump_file, "w");
      for (int i = 0; i < dump_words; i++)
        $fdisplay(fd, "%08h", dut.u_dmem.mem[((dump_base - 32'h0001_0000) >> 2) + i]);
      $fclose(fd);
    end

    if ($value$plusargs("cov=%s", cov_file)) begin
      fd = $fopen(cov_file, "a");
      $fdisplay(fd, "test=%s pass=%0d cycles=%0d retired=%0d load_use=%0d redirect=%0d freeze=%0d fwd_mem_a=%0d fwd_wb_a=%0d fwd_mem_b=%0d fwd_wb_b=%0d irq=%0d exc=%0d mret=%0d acc_ops=%0d acc_int8=%0d acc_relu=%0d acc_bias=%0d acc_err=%0d dma_rd=%0d dma_wr=%0d op_lui=%0d op_auipc=%0d op_jal=%0d op_jalr=%0d op_branch=%0d op_load=%0d op_store=%0d op_imm=%0d op_reg=%0d op_system=%0d op_misc=%0d cause0=%0d cause1=%0d cause2=%0d cause3=%0d cause4=%0d cause5=%0d cause6=%0d cause7=%0d cause11=%0d",
                 name, pass, cyc, cov_retired, cov_load_use, cov_ex_redirect, cov_freeze,
                 cov_fwd_mem_a, cov_fwd_wb_a, cov_fwd_mem_b, cov_fwd_wb_b, cov_irq, cov_exc,
                 cov_mret, cov_acc_ops, cov_acc_int8, cov_acc_relu, cov_acc_bias, cov_acc_err,
                 cov_dma_reads, cov_dma_writes, cov_op[0], cov_op[1], cov_op[2], cov_op[3],
                 cov_op[4], cov_op[5], cov_op[6], cov_op[7], cov_op[8], cov_op[9], cov_op[10],
                 cov_cause[0], cov_cause[1], cov_cause[2], cov_cause[3], cov_cause[4],
                 cov_cause[5], cov_cause[6], cov_cause[7], cov_cause[11]);
      $fclose(fd);
    end
    $finish;
  endtask

endmodule
