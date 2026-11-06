`timescale 1ns/1ps
// tb_sa_ctrl: the control alone, with no array. Every cycle of a run is compared
// with what the phases should give: clear, feeding with the right delay, drain
// order, busy, done and the cycle count. Also START in every busy cycle, START
// again from DONE, and reset during a run.
module tb_sa_ctrl;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0, start = 0;
    reg  [127:0] af = 0, bf = 0;
    wire [ 31:0] a_west, b_north, cycles;
    wire         clr, busy, done, c_we;
    wire [  3:0] c_idx;
    sa_ctrl dut (.clk(clk), .rst_n(rst_n), .start(start), .a_flat(af), .b_flat(bf),
                 .a_west(a_west), .b_north(b_north), .clr(clr), .busy(busy), .done(done),
                 .cycles(cycles), .c_we(c_we), .c_idx(c_idx));

    integer errors = 0, checks = 0, runs = 0;

    task check1(input got, input want, input integer n);
        begin
            checks = checks + 1;
            if (got !== want) begin
                errors = errors + 1;
                $display("ERROR run %0d cycle %0d: control signal %b, want %b", runs, n, got, want);
            end
        end
    endtask

    task check_idle;
        begin
            check1(busy, 1'b0, -1);
            check1(done, 1'b0, -1);
            check1(clr,  1'b0, -1);
            check1(c_we, 1'b0, -1);
            check1(cycles === 32'd0, 1'b1, -1);
            check1(a_west === 32'd0 && b_north === 32'd0, 1'b1, -1);
        end
    endtask
