`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// sa_pe: one processing element of the systolic array.
//   acc += a * b  (INT8 x INT8, accumulated in INT32), in one DSP48.
//   a moves on to the right, b moves on down, one cycle per PE.
// The product is registered (m), then added (acc), so a pair at the inputs
// is in acc two clock edges later. When no data is passing, the array is fed
// zeros, so the product is 0 and acc keeps its value.
////////////////////////////////////////////////////////////////////////////
(* use_dsp = "yes" *)
module sa_pe (
    input                    clk,
    input                    clr,           // clear the accumulator
    input      signed [ 7:0] a_in,
    input      signed [ 7:0] b_in,
    output reg signed [ 7:0] a_out,
    output reg signed [ 7:0] b_out,
    output reg signed [31:0] acc
);
    reg signed [15:0] m;

    always @(posedge clk) begin
        a_out <= a_in;
        b_out <= b_in;
        m     <= a_in * b_in;
        if (clr) acc <= 32'sd0;
        else     acc <= acc + m;
    end
endmodule
