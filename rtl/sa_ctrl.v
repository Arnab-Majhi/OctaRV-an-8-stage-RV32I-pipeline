`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// sa_ctrl: control of the systolic array.
//   IDLE -> LOAD (clear accumulators) -> COMPUTE (feed A and B) ->
//   DRAIN (copy C out, one word per cycle) -> DONE (until the next START)
//
// Feeding: at count t, row i gets A[i][t-i] and column j gets B[t-j][j], zero
// outside 0..3. So A[i][k] and B[k][j] meet in PE(i, j), t = i + j + k later.
// The last pair enters at t = 6 and reaches PE(3,3) 3 cycles later; the feeder
// register and the two PE registers add 2 more edges, so C is complete after
// t = 11. One matrix takes 1 + 12 + 16 = 29 cycles.
////////////////////////////////////////////////////////////////////////////
module sa_ctrl (
    input              clk,
    input              rst_n,
    input              start,               // ignored unless idle or done
    input      [127:0] a_flat,              // [8*(4*i + j) +: 8] = A[i][j]
    input      [127:0] b_flat,              // [8*(4*k + j) +: 8] = B[k][j]
    output reg [ 31:0] a_west,
    output reg [ 31:0] b_north,
    output             clr,
    output             busy,
    output             done,
    output reg [ 31:0] cycles,
    output             c_we,
    output     [  3:0] c_idx
);
    localparam S_IDLE = 3'd0, S_LOAD = 3'd1, S_COMPUTE = 3'd2, S_DRAIN = 3'd3, S_DONE = 3'd4;
    localparam T_LAST = 4'd11;

    reg [2:0] st;
    reg [3:0] t;

