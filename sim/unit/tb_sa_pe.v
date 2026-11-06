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

    initial begin
        vals[0] = -128; vals[1] = 127; vals[2] = 0; vals[3] = 1;
        vals[4] = -1;   vals[5] = 64;  vals[6] = -64; vals[7] = 100;
        clear;
        // every pair: product in acc two edges after the inputs
        for (x = 0; x < 8; x = x + 1)
            for (y = 0; y < 8; y = y + 1) begin
                clear;
                a = vals[x]; b = vals[y];
                @(negedge clk);
                check(a_out, vals[x], "a_out");
                check(b_out, vals[y], "b_out");
                a = 0; b = 0;
                @(negedge clk);
                check(acc, vals[x] * vals[y], "product");
            end
        // 16 x (-128 x -128) stays exact in 32 bits, and zeros leave acc alone
        clear;
        total = 0;
        repeat (16) begin
            a = -128; b = -128; total = total + 16384;
            @(negedge clk);
        end
        a = 0; b = 0;
        repeat (5) @(negedge clk);
        check(acc, total, "accumulate");
        repeat (5) @(negedge clk);
        check(acc, total, "hold");
        clear;
        repeat (2) @(negedge clk);
        check(acc, 0, "clear");

        if (errors == 0) $display("PASS tb_sa_pe (%0d checks)", cases);
        else             $display("FAIL tb_sa_pe errors=%0d", errors);
        $finish;
    end

    initial begin
        #1000000 $display("FAIL tb_sa_pe timeout"); $finish;
    end
endmodule
