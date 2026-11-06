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

    // Cycle n = 1 is LOAD, 2..13 COMPUTE, 14..29 DRAIN, 30.. DONE. The feeders are
    // registered, so count t of COMPUTE shows at the outputs in cycle t + 3.
    task check_cycle(input integer n);
        integer i, t, k;
        reg [31:0] wa, wb;
        begin
            check1(clr,  n == 1, n);
            check1(busy, n >= 1 && n <= 29, n);
            check1(done, n >= 30, n);
            check1(c_we, n >= 14 && n <= 29, n);
            if (n >= 14 && n <= 29) check1(c_idx === (n - 14), 1'b1, n);
            check1(cycles === ((n <= 30) ? n - 1 : 29), 1'b1, n);
            t = n - 3;
            for (i = 0; i < 4; i = i + 1) begin
                k = t - i;
                wa[8*i +: 8] = (k >= 0 && k < 4) ? af[8*(4*i + k) +: 8] : 8'h00;
                wb[8*i +: 8] = (k >= 0 && k < 4) ? bf[8*(4*k + i) +: 8] : 8'h00;
            end
            check1(a_west === wa, 1'b1, n);
            check1(b_north === wb, 1'b1, n);
        end
    endtask

    // one whole run; a second START is given in cycle extra (0 = none)
    task one_run(input integer extra);
        integer n;
        begin
            @(negedge clk) start = 1;
            @(negedge clk) start = 0;
            for (n = 1; n <= 34; n = n + 1) begin
                check_cycle(n);
                start = (n == extra);
                @(negedge clk);
            end
            start = 0;
            runs = runs + 1;
        end
    endtask

    integer s, seed = 32'h15C7;
    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        check_idle;

        // every byte different, so a wrong element or a wrong delay shows
        af = 128'h44_43_42_41_34_33_32_31_24_23_22_21_14_13_12_11;
        bf = 128'hC4_C3_C2_C1_B4_B3_B2_B1_A4_A3_A2_A1_94_93_92_91;
        one_run(0);
        one_run(0);                     // START again from DONE
        for (s = 1; s <= 29; s = s + 1) one_run(s);   // ignored in every busy cycle

        af = {$random(seed), $random(seed), $random(seed), $random(seed)};
        bf = {$random(seed), $random(seed), $random(seed), $random(seed)};
        one_run(0);

        // reset during COMPUTE, then during DRAIN: back to idle, and it still works
        for (s = 5; s <= 20; s = s + 15) begin
            @(negedge clk) start = 1;
            @(negedge clk) start = 0;
            repeat (s) @(negedge clk);
            rst_n = 0;
            repeat (2) @(negedge clk);
            rst_n = 1;
            check_idle;
            one_run(0);
        end

        if (errors == 0) $display("PASS tb_sa_ctrl (%0d runs, %0d checks)", runs, checks);
        else             $display("FAIL tb_sa_ctrl errors=%0d", errors);
        $finish;
    end

    initial begin
        #1000000 $display("FAIL tb_sa_ctrl timeout"); $finish;
    end
endmodule
