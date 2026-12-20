// =============================================================================
// RAVEN SoC - Accelerator Controller (FSM + DMA sequencer + systolic feeder)
//
// Operation C[MxN] = post( A[MxK] x B[KxN] (+ bias) ), 1 <= M,K,N <= DIM.
// Memory layout (byte addresses in data memory, all word aligned):
//   A    : row-major INT8, row pitch 8 bytes   (A[i][k] at A_ADDR + 8i + k)
//   B    : row-major INT8, row pitch 8 bytes   (B[k][j] at B_ADDR + 8k + j)
//   bias : INT32 per output column             (bias[j] at BIAS_ADDR + 4j)
//   C    : INT32 mode -> row pitch 32 bytes    (C[i][j] at C_ADDR + 32i + 4j)
//          INT8  mode -> row pitch  8 bytes    (C[i][j] at C_ADDR +  8i + j)
//
// Sequence: LOAD_A (2M words) -> LOAD_B (2K words) -> LOAD_BIAS (N words,
// optional) -> CLEAR -> COMPUTE (M+N+K-2 cycles) -> for each row: POST
// (capture post-processed row) + WRITE (N or ceil(N/4) words) -> DONE.
// Any DMA error, invalid dimension or misaligned address aborts with ERR.
// =============================================================================
module accelerator_controller #(
  parameter int DIM = 8
)(
  input  logic                 clk,
  input  logic                 rst_n,
  // configuration (sampled on start)
  input  logic                 start,
  input  logic                 relu_en_i,
  input  logic                 bias_en_i,
  input  logic                 out_int8_i,
  input  logic [31:0]          a_addr_i,
  input  logic [31:0]          b_addr_i,
  input  logic [31:0]          c_addr_i,
  input  logic [31:0]          bias_addr_i,
  input  logic [3:0]           dim_m_i,
  input  logic [3:0]           dim_k_i,
  input  logic [3:0]           dim_n_i,
  input  logic [4:0]           shift_i,
  // status
  output logic                 busy,
  output logic                 op_done,
  output logic                 op_err,
  output logic [31:0]          op_cycles,
  // latched configuration to the datapath
  output logic                 relu_en,
  output logic                 out_int8,
  output logic [4:0]           shift,
  output logic [3:0]           dim_n,
  // DMA master
  output logic                 dma_req,
  output logic                 dma_we,
  output logic [31:0]          dma_addr,
  output logic [31:0]          dma_wdata,
  input  logic                 dma_gnt,
  input  logic [31:0]          dma_rdata,
  input  logic                 dma_err,
  // buffer control
  output logic                 act_we,
  output logic                 wt_we,
  output logic [$clog2(DIM*DIM/4)-1:0] buf_waddr,
  output logic                 bias_we,
  output logic                 bias_clear,
  output logic [31:0]          buf_wdata,
  input  logic [DIM*DIM*8-1:0] act_data,
  input  logic [DIM*DIM*8-1:0] wt_data,
  // systolic array control
  output logic                 sa_en,
  output logic                 sa_clr,
  output logic [DIM*8-1:0]     a_row,
  output logic [DIM*8-1:0]     b_col,
  // post-processing / result buffer
  output logic [$clog2(DIM)-1:0] row_sel,
  output logic                 res_capture,
  output logic [$clog2(DIM)-1:0] res_word,
  input  logic [31:0]          res_data
);

  typedef enum logic [3:0] {
    S_IDLE, S_LOAD_A, S_LOAD_B, S_LOAD_BIAS, S_CLEAR, S_COMPUTE, S_POST, S_WRITE, S_DONE
  } state_t;

  state_t state;

  // latched configuration
  logic        bias_en;
  logic [31:0] a_addr, b_addr, c_addr, bias_addr;
  logic [3:0]  dim_m, dim_k;
  logic        err_q;

  // counters
  logic [4:0]  cnt;        // word counter for loads / writes
  logic [4:0]  step;       // systolic step
  logic [3:0]  row;        // output row being written
  logic [31:0] cyc;

  logic [4:0]  n_a_words, n_b_words, n_bias_words, n_c_words, n_steps;
  assign n_a_words    = {dim_m, 1'b0};
  assign n_b_words    = {dim_k, 1'b0};
  assign n_bias_words = {1'b0, dim_n};
  assign n_c_words    = out_int8 ? ((dim_n > 4'd4) ? 5'd2 : 5'd1) : {1'b0, dim_n};
  assign n_steps      = {1'b0, dim_m} + {1'b0, dim_k} + {1'b0, dim_n} - 5'd2;

  // configuration legality check at start
  logic cfg_ok;
  always_comb begin
    cfg_ok = (dim_m_i >= 4'd1) && (dim_m_i <= 4'(DIM)) &&
             (dim_k_i >= 4'd1) && (dim_k_i <= 4'(DIM)) &&
             (dim_n_i >= 4'd1) && (dim_n_i <= 4'(DIM)) &&
             (a_addr_i[1:0] == 2'b00) && (b_addr_i[1:0] == 2'b00) &&
             (c_addr_i[1:0] == 2'b00) && (!bias_en_i || bias_addr_i[1:0] == 2'b00);
  end

  // ---------------------------------------------------------------------------
  // FSM
  // ---------------------------------------------------------------------------
  logic last_word, xfer_ok;
  assign xfer_ok = dma_req && dma_gnt && !dma_err;

  always_comb begin
    case (state)
      S_LOAD_A:    last_word = (cnt == n_a_words - 5'd1);
      S_LOAD_B:    last_word = (cnt == n_b_words - 5'd1);
      S_LOAD_BIAS: last_word = (cnt == n_bias_words - 5'd1);
      S_WRITE:     last_word = (cnt == n_c_words - 5'd1);
      default:     last_word = 1'b0;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE; cnt <= '0; step <= '0; row <= '0; cyc <= '0; err_q <= 1'b0;
      bias_en <= 1'b0; relu_en <= 1'b0; out_int8 <= 1'b0; shift <= '0;
      a_addr <= '0; b_addr <= '0; c_addr <= '0; bias_addr <= '0;
      dim_m <= 4'd1; dim_k <= 4'd1; dim_n <= 4'd1;
    end else begin
      if (state != S_IDLE) cyc <= cyc + 32'd1;

      // any DMA error aborts the operation
      if (dma_req && dma_gnt && dma_err) begin
        err_q <= 1'b1;
        state <= S_DONE;
      end else begin
        case (state)
          S_IDLE: if (start) begin
            bias_en <= bias_en_i; relu_en <= relu_en_i; out_int8 <= out_int8_i; shift <= shift_i;
            a_addr <= a_addr_i; b_addr <= b_addr_i; c_addr <= c_addr_i; bias_addr <= bias_addr_i;
            dim_m <= dim_m_i; dim_k <= dim_k_i; dim_n <= dim_n_i;
            cnt <= '0; cyc <= 32'd1; err_q <= !cfg_ok;
            if (cfg_ok) state <= S_LOAD_A;
            else        state <= S_DONE;
          end
          S_LOAD_A: if (xfer_ok) begin
            cnt <= last_word ? 5'd0 : cnt + 5'd1;
            if (last_word) state <= S_LOAD_B;
          end
          S_LOAD_B: if (xfer_ok) begin
            cnt <= last_word ? 5'd0 : cnt + 5'd1;
            if (last_word) begin
              if (bias_en) state <= S_LOAD_BIAS;
              else         state <= S_CLEAR;
            end
          end
          S_LOAD_BIAS: if (xfer_ok) begin
            cnt <= last_word ? 5'd0 : cnt + 5'd1;
            if (last_word) state <= S_CLEAR;
          end
          S_CLEAR: begin
            step  <= '0;
            state <= S_COMPUTE;
          end
          S_COMPUTE: begin
            step <= step + 5'd1;
            if (step == n_steps - 5'd1) begin
              row   <= '0;
              state <= S_POST;
            end
          end
          S_POST: begin
            cnt   <= '0;
            state <= S_WRITE;
          end
          S_WRITE: if (xfer_ok) begin
            cnt <= last_word ? 5'd0 : cnt + 5'd1;
            if (last_word) begin
              if (row == dim_m - 4'd1) state <= S_DONE;
              else begin
                row   <= row + 4'd1;
                state <= S_POST;
              end
            end
          end
          S_DONE: state <= S_IDLE;
          default: state <= S_IDLE;
        endcase
      end
    end
  end

  assign busy    = (state != S_IDLE);
  assign op_done = (state == S_DONE);
  assign op_err  = err_q;
  // live counter: sampled by the register block on the op_done (S_DONE) cycle
  assign op_cycles = cyc;

  // ---------------------------------------------------------------------------
  // DMA request generation
  // ---------------------------------------------------------------------------
  logic [31:0] c_row_base;
  assign c_row_base = c_addr + (out_int8 ? {25'd0, row, 3'd0} : {23'd0, row, 5'd0});

  always_comb begin
    dma_req   = 1'b0;
    dma_we    = 1'b0;
    dma_addr  = 32'd0;
    dma_wdata = res_data;
    case (state)
      S_LOAD_A:    begin dma_req = 1'b1; dma_addr = a_addr    + {25'd0, cnt, 2'b00}; end
      S_LOAD_B:    begin dma_req = 1'b1; dma_addr = b_addr    + {25'd0, cnt, 2'b00}; end
      S_LOAD_BIAS: begin dma_req = 1'b1; dma_addr = bias_addr + {25'd0, cnt, 2'b00}; end
      S_WRITE:     begin dma_req = 1'b1; dma_we = 1'b1;
                         dma_addr = c_row_base + {25'd0, cnt, 2'b00}; end
      default: ;
    endcase
  end

  // buffer writes (data captured on the granted read)
  assign buf_wdata  = dma_rdata;
  assign buf_waddr  = cnt[$clog2(DIM*DIM/4)-1:0];
  assign act_we     = (state == S_LOAD_A)    && xfer_ok;
  assign wt_we      = (state == S_LOAD_B)    && xfer_ok;
  assign bias_we    = (state == S_LOAD_BIAS) && xfer_ok;
  assign bias_clear = (state == S_IDLE) && start;

  // ---------------------------------------------------------------------------
  // Systolic feeder: row i gets A[i][step-i], column j gets B[step-j][j]
  // (zero outside 0 <= k < K)
  // ---------------------------------------------------------------------------
  assign sa_en  = (state == S_COMPUTE);
  assign sa_clr = (state == S_CLEAR);

  genvar gi;
  generate
    for (gi = 0; gi < DIM; gi++) begin : g_feed
      logic [4:0] k_idx;          // reduction index presented to row/column gi
      logic       k_ok;
      logic [7:0] a_sel [DIM];    // A[gi][*]
      logic [7:0] b_sel [DIM];    // B[*][gi]
      assign k_idx = step - 5'(gi);
      assign k_ok  = (step >= 5'(gi)) && (k_idx < {1'b0, dim_k});
      for (genvar kk = 0; kk < DIM; kk++) begin : g_k
        assign a_sel[kk] = act_data[(gi*DIM + kk)*8 +: 8];
        assign b_sel[kk] = wt_data[(kk*DIM + gi)*8 +: 8];
      end
      assign a_row[gi*8 +: 8] = k_ok ? a_sel[k_idx[2:0]] : 8'd0;
      assign b_col[gi*8 +: 8] = k_ok ? b_sel[k_idx[2:0]] : 8'd0;
    end
  endgenerate

  assign row_sel     = row[$clog2(DIM)-1:0];
  assign res_capture = (state == S_POST);
  assign res_word    = cnt[$clog2(DIM)-1:0];

endmodule
