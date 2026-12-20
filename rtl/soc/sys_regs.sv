// =============================================================================
// RAVEN SoC - System / Debug & Status Registers
// Registers (offsets from raven_pkg::SYS_BASE):
//   0x00 CHIP_ID    (RO) 0x5241564E "RAVN"
//   0x04 SCRATCH    (RW) general purpose
//   0x08 GPIO_OUT   (RW) [7:0] drives the gpio_o pins
//   0x0C TIMER_CNT  (RW) free-running when enabled; write to reload
//   0x10 TIMER_CMP  (RW) timer interrupt when TIMER_CNT >= TIMER_CMP
//   0x14 TIMER_CTRL (RW) [0] enable
//   0x18 TEST_STATUS(RW) write 1 = PASS, any other non-zero = FAIL code;
//                        drives test_done_o / test_pass_o
//   0x1C SOC_STATUS (RO) [0] accelerator busy, [1] CPU ext irq line
// =============================================================================
module sys_regs
(
  input  logic        clk,
  input  logic        rst_n,
  input  logic        req,
  input  logic        we,
  input  logic [3:0]  be,
  input  logic [7:0]  addr,
  input  logic [31:0] wdata,
  output logic [31:0] rdata,
  input  logic        acc_busy,
  input  logic        cpu_irq,
  output logic [7:0]  gpio_o,
  output logic        timer_irq,
  output logic        test_done_o,
  output logic        test_pass_o
);

  logic [31:0] scratch, timer_cnt, timer_cmp, test_status;
  logic        timer_en;

  logic [31:0] bmask;
  assign bmask = {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};

  logic wr;
  assign wr = req && we;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      scratch <= '0; gpio_o <= '0; timer_cnt <= '0; timer_cmp <= 32'hFFFF_FFFF;
      timer_en <= 1'b0; test_status <= '0;
    end else begin
      if (wr && addr == 8'h0C)      timer_cnt <= (timer_cnt & ~bmask) | (wdata & bmask);
      else if (timer_en)            timer_cnt <= timer_cnt + 32'd1;

      if (wr) begin
        case (addr)
          8'h04: scratch     <= (scratch & ~bmask) | (wdata & bmask);
          8'h08: if (be[0]) gpio_o <= wdata[7:0];
          8'h10: timer_cmp   <= (timer_cmp & ~bmask) | (wdata & bmask);
          8'h14: if (be[0]) timer_en <= wdata[0];
          8'h18: test_status <= (test_status & ~bmask) | (wdata & bmask);
          default: ;
        endcase
      end
    end
  end

  assign timer_irq   = timer_en && (timer_cnt >= timer_cmp);
  assign test_done_o = (test_status != 32'd0);
  assign test_pass_o = (test_status == 32'd1);

  always_comb begin
    case (addr)
      8'h00:   rdata = raven_pkg::CHIP_ID_VALUE;
      8'h04:   rdata = scratch;
      8'h08:   rdata = {24'd0, gpio_o};
      8'h0C:   rdata = timer_cnt;
      8'h10:   rdata = timer_cmp;
      8'h14:   rdata = {31'd0, timer_en};
      8'h18:   rdata = test_status;
      8'h1C:   rdata = {30'd0, cpu_irq, acc_busy};
      default: rdata = 32'd0;
    endcase
  end

endmodule
