// =============================================================================
// RAVEN SoC - Protocol / invariant assertions
// Immediate assertions evaluated every clock (portable: Icarus + Verilator).
// Instantiated by the SoC testbench with hierarchical connections.
// A violation prints the check name and increments 'errors'; the testbench
// fails the test if errors != 0.
// =============================================================================
module raven_assertions (
  input logic        clk,
  input logic        rst_n,
  // CPU
  input logic [31:0] pc_f,
  input logic        dbus_req,
  input logic        dbus_gnt,
  input logic        dbus_we,
  input logic [31:0] dbus_addr,
  input logic [31:0] dbus_wdata,
  input logic [3:0]  dbus_be,
  input logic        load_use,
  input logic        ex_redirect,
  input logic        trap_take,
  input logic        mret_take,
  input logic        freeze,
  input logic [31:0] rf_x0_probe,     // register file read of x0
  // interconnect
  input logic        dma_req,
  input logic [31:0] dma_addr,
  input logic        cpu_dmem_sel,     // CPU addresses DMEM this cycle
  // accelerator
  input logic        acc_busy,
  input logic        sa_en,
  input logic        sa_clr,
  input logic        acc_start,
  input logic [3:0]  acc_state,
  output int         errors
);

  initial errors = 0;

  // previous-cycle values for stability checks
  logic        p_freeze;
  logic [31:0] p_addr, p_wdata;
  logic        p_we;
  logic [3:0]  p_be;
  logic        p_busy;

  always @(posedge clk) begin
    p_freeze <= rst_n && freeze;
    p_addr   <= dbus_addr;
    p_wdata  <= dbus_wdata;
    p_we     <= dbus_we;
    p_be     <= dbus_be;
    p_busy   <= acc_busy;
  end

  task automatic fail(input string what);
    errors++;
    $display("[ASSERT] %0t: %s", $time, what);
  endtask

  always @(posedge clk) if (rst_n) begin
    // ---------------- CPU ----------------
    if (^pc_f === 1'bx)                          fail("PC is X after reset");
    if (pc_f[1:0] != 2'b00)                      fail("PC not word aligned");
    if (rf_x0_probe !== 32'd0)                   fail("x0 reads non-zero");
    if (^{dbus_req, dma_req} === 1'bx)           fail("bus request is X");
    if (dbus_req && dbus_addr[1:0] != 2'b00)     fail("CPU bus address not word aligned");
    if (dbus_req && dbus_be == 4'b0000)          fail("CPU bus request with no byte enable");
    if (load_use && ex_redirect)                 fail("load-use stall and EX redirect together");
    if (trap_take && mret_take)                  fail("trap and MRET in the same cycle");
    if (freeze && trap_take)                     fail("trap taken while bus frozen");
    // a frozen (un-granted) request must be held stable until granted
    if (p_freeze && dbus_req &&
        (dbus_addr != p_addr || dbus_we != p_we || dbus_be != p_be ||
         (dbus_we && dbus_wdata != p_wdata)))     fail("CPU request changed while waiting for grant");
    if (p_freeze && !dbus_req && !trap_take)     fail("CPU request dropped while waiting for grant");

    // ---------------- interconnect ----------------
    if (dma_req && cpu_dmem_sel && dbus_req && dbus_gnt)
                                                 fail("CPU granted DMEM while DMA owns it");
    if (dma_req && dma_addr[1:0] != 2'b00)       fail("DMA address not word aligned");

    // ---------------- accelerator ----------------
    if (sa_en && sa_clr)                         fail("systolic enable and clear together");
    if (sa_en && !acc_busy)                      fail("systolic array active while idle");
    if (dma_req && !acc_busy)                    fail("DMA request while accelerator idle");
    if (acc_start && p_busy)                     fail("START accepted while busy");
    if (acc_state > 4'd8)                        fail("accelerator FSM in illegal state");
  end

endmodule
