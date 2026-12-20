// =============================================================================
// RAVEN SoC - DIM x DIM Output-Stationary Systolic Array
//
//            b_col[0]  b_col[1]        b_col[DIM-1]
//               |         |                 |
//   a_row[0] -> PE00 ->  PE01 -> ...  ->  PE0(D-1)
//               |         |                 |
//   a_row[1] -> PE10 ->  PE11 -> ...
//               ...
// PE(i,j) sees a_row[i] delayed by j cycles and b_col[j] delayed by i cycles.
// The controller skews the inputs so that at step t, row i is fed
// A[i][t-i] and column j is fed B[t-j][j]; PE(i,j) then multiplies
// A[i][k]*B[k][j] with k = t-i-j and accumulates C[i][j] in place.
// =============================================================================
module systolic_array #(
  parameter int DIM   = 8,
  parameter int ACC_W = 32
)(
  input  logic                     clk,
  input  logic                     rst_n,
  input  logic                     en,
  input  logic                     clr,
  input  logic [DIM*8-1:0]         a_row,    // a_row[i*8 +: 8] feeds row i
  input  logic [DIM*8-1:0]         b_col,    // b_col[j*8 +: 8] feeds column j
  output logic [DIM*DIM*ACC_W-1:0] acc_o     // acc (i,j) at [(i*DIM+j)*ACC_W +: ACC_W]
);

  // horizontal (a) and vertical (b) interconnect
  logic [7:0] a_bus [DIM][DIM+1];
  logic [7:0] b_bus [DIM+1][DIM];

  genvar i, j;
  generate
    for (i = 0; i < DIM; i++) begin : g_row_in
      assign a_bus[i][0] = a_row[i*8 +: 8];
    end
    for (j = 0; j < DIM; j++) begin : g_col_in
      assign b_bus[0][j] = b_col[j*8 +: 8];
    end

    for (i = 0; i < DIM; i++) begin : g_row
      for (j = 0; j < DIM; j++) begin : g_col
        processing_element #(.ACC_W(ACC_W)) u_pe (
          .clk   (clk),
          .rst_n (rst_n),
          .en    (en),
          .clr   (clr),
          .a_in  (a_bus[i][j]),
          .b_in  (b_bus[i][j]),
          .a_out (a_bus[i][j+1]),
          .b_out (b_bus[i+1][j]),
          .acc   (acc_o[(i*DIM+j)*ACC_W +: ACC_W])
        );
      end
    end
  endgenerate

endmodule
