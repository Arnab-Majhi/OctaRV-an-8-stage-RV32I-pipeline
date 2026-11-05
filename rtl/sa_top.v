`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// sa_top: 4x4 systolic matrix multiplier, C = A x B (signed INT8 -> INT32):
// control + array. During the drain, c_we/c_idx/c_data deliver the 16 results.
////////////////////////////////////////////////////////////////////////////
module sa_top (
    input          clk,
    input          rst_n,
    input          start,
    input  [127:0] a_flat,
    input  [127:0] b_flat,
    output         busy,
    output         done,
    output [ 31:0] cycles,
    output         c_we,
    output [  3:0] c_idx,
    output [ 31:0] c_data
);
    wire [ 31:0] a_west, b_north;
    wire         clr;
    wire [511:0] c_flat;

    sa_ctrl u_ctrl (
        .clk(clk), .rst_n(rst_n), .start(start), .a_flat(a_flat), .b_flat(b_flat),
        .a_west(a_west), .b_north(b_north), .clr(clr), .busy(busy), .done(done),
        .cycles(cycles), .c_we(c_we), .c_idx(c_idx));

    sa_array4x4 u_array (
        .clk(clk), .clr(clr), .a_west(a_west), .b_north(b_north), .c_flat(c_flat));

    assign c_data = c_flat[32*c_idx +: 32];
endmodule
