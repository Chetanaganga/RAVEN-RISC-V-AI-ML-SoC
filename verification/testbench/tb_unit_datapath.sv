// =============================================================================
// RAVEN SoC - Unit tests: mac_unit (exhaustive) and quantization/activation
//  * all 65,536 signed INT8 x INT8 products, accumulated onto 4 different
//    accumulator values (0, +max-safe, -max-safe, random) at ACC_W = 20
//  * quantization_unit: every shift 0..31 on 4,000 random + boundary inputs
//  * activation_unit: saturating bias add + ReLU boundary cases
// Reference values are computed with SystemVerilog longint arithmetic.
// =============================================================================
`timescale 1ns/1ps
module tb_unit_datapath;

  localparam int ACC_W = 20;

  logic signed [7:0]       a, b;
  logic signed [ACC_W-1:0] acc_in, acc_out;
  mac_unit #(.ACC_W(ACC_W)) u_mac (.a, .b, .acc_in, .acc_out);

  logic signed [31:0] qx;
  logic        [4:0]  qs;
  logic signed [7:0]  qy;
  quantization_unit u_q (.x(qx), .shift(qs), .y(qy));

  logic signed [31:0] aa, ab, ay;
  logic               arelu;
  activation_unit u_a (.acc(aa), .bias(ab), .relu_en(arelu), .y(ay));

  int errors = 0, checks = 0;

  function automatic longint sat(input longint v, input longint lo, input longint hi);
    return (v < lo) ? lo : ((v > hi) ? hi : v);
  endfunction

  function automatic longint qref(input longint x, input int s);
    longint v;
    v = (s == 0) ? x : ((x + (longint'(1) << (s - 1))) >>> s);
    return sat(v, -128, 127);
  endfunction

  initial begin
    longint bases [4];
    bases[0] = 0; bases[1] = 131072 * 3; bases[2] = -131072 * 3; bases[3] = 12345;

    // ---- exhaustive MAC ----
    foreach (bases[bi]) begin
      for (int i = -128; i < 128; i++) begin
        for (int j = -128; j < 128; j++) begin
          a = i; b = j; acc_in = bases[bi];
          #1;
          checks++;
          if (acc_out !== ACC_W'(bases[bi] + i * j)) begin
            errors++;
            if (errors < 10) $display("MAC FAIL %0d*%0d+%0d -> %0d", i, j, bases[bi], acc_out);
          end
        end
      end
    end
    $display("mac_unit: %0d checks", checks);

    // ---- quantization ----
    for (int s = 0; s < 32; s++) begin
      for (int t = 0; t < 4000; t++) begin
        case (t)
          0: qx = 32'sh7FFF_FFFF;
          1: qx = 32'sh8000_0000;
          2: qx = 0;
          3: qx = -1;
          4: qx = 127;
          5: qx = -128;
          6: qx = (s > 0) ? (32'sd1 <<< (s - 1)) : 1;           // exact tie
          7: qx = (s > 0) ? -(32'sd1 <<< (s - 1)) : -1;         // negative tie
          default: qx = $urandom;
        endcase
        qs = 5'(s);
        #1;
        checks++;
        if (qy !== 8'(qref(qx, s))) begin
          errors++;
          if (errors < 20) $display("QUANT FAIL x=%0d s=%0d -> %0d exp %0d", qx, s, qy, qref(qx, s));
        end
      end
    end

    // ---- bias add + ReLU ----
    for (int t = 0; t < 20000; t++) begin
      case (t % 8)
        0: begin aa = 32'sh7FFF_FFFF; ab = $urandom % 1000; end
        1: begin aa = 32'sh8000_0000; ab = -($urandom % 1000); end
        default: begin aa = $urandom; ab = $urandom; end
      endcase
      arelu = t[0];
      #1;
      checks++;
      begin
        longint r;
        r = sat(longint'(aa) + longint'(ab), -2147483648, 2147483647);
        if (arelu && r < 0) r = 0;
        if (ay !== 32'(r)) begin
          errors++;
          if (errors < 30) $display("ACT FAIL %0d+%0d relu=%0d -> %0d exp %0d", aa, ab, arelu, ay, r);
        end
      end
    end

    $display("UNIT RESULT %s : %0d checks, %0d errors", errors == 0 ? "PASS" : "FAIL", checks, errors);
    $finish;
  end

endmodule
