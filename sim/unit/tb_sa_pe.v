`timescale 1ns/1ps
// tb_sa_pe: one processing element: products of the INT8 extremes, a and b
// passed on after one cycle, accumulation, clear.
module tb_sa_pe;
    reg clk = 0;  always #5 clk = ~clk;
    reg clr = 1;
    reg signed [7:0] a = 0, b = 0;
    wire signed [7:0] a_out, b_out;
    wire signed [31:0] acc;
    sa_pe dut (.clk(clk), .clr(clr), .a_in(a), .b_in(b), .a_out(a_out), .b_out(b_out), .acc(acc));

    integer errors = 0, x, y, total, cases = 0;
    integer vals [0:7];

    task check; input integer got, want; input [8*16-1:0] what;
        begin
            cases = cases + 1;
            if (got !== want) begin
                errors = errors + 1;
                $display("ERROR %0s: got %0d, want %0d", what, got, want);
            end
        end
    endtask

    task clear;
        begin
            a = 0; b = 0;
            repeat (3) @(negedge clk);       // the old product leaves m
            clr = 1; @(negedge clk); clr = 0;
        end
    endtask

