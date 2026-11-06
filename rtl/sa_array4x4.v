`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// sa_array4x4: 16 processing elements in a 4x4 grid (output-stationary).
//   a_west[8*i +: 8]  enters row i from the left
//   b_north[8*j +: 8] enters column j from the top
//   c_flat[32*(4*i + j) +: 32] = accumulator of PE(i, j) = C[i][j]
////////////////////////////////////////////////////////////////////////////
module sa_array4x4 (
    input          clk,
    input          clr,
    input  [ 31:0] a_west,
    input  [ 31:0] b_north,
    output [511:0] c_flat
);
    wire [7:0] ah [0:3][0:4];               // a between the columns of row i
    wire [7:0] bv [0:4][0:3];               // b between the rows of column j

    genvar i, j;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_edge
            assign ah[i][0] = a_west[8*i +: 8];
            assign bv[0][i] = b_north[8*i +: 8];
        end
        for (i = 0; i < 4; i = i + 1) begin : g_row
            for (j = 0; j < 4; j = j + 1) begin : g_col
                sa_pe u_pe (
                    .clk(clk), .clr(clr),
                    .a_in(ah[i][j]), .b_in(bv[i][j]),
                    .a_out(ah[i][j+1]), .b_out(bv[i+1][j]),
                    .acc(c_flat[32*(4*i + j) +: 32]));
            end
        end
    endgenerate
endmodule
