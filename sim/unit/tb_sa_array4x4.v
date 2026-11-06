`timescale 1ns/1ps
// tb_sa_array4x4: the 4x4 grid alone, fed by the testbench instead of sa_ctrl.
// Checks the clear, that one a and one b meet in exactly one PE (for all 16 PEs),
// and whole matrices: results, when they finish, and that they then stay.
module tb_sa_array4x4;
    reg clk = 0;  always #5 clk = ~clk;
    reg clr = 1;
    reg  [ 31:0] a_west = 0, b_north = 0;
    wire [511:0] c_flat;
    sa_array4x4 dut (.clk(clk), .clr(clr), .a_west(a_west), .b_north(b_north), .c_flat(c_flat));

    integer errors = 0, checks = 0, matrices = 0;
    reg [127:0] af, bf;

    task check_c(input integer i, input integer j, input integer want);
        begin
            checks = checks + 1;
            if ($signed(c_flat[32*(4*i + j) +: 32]) !== want) begin
                errors = errors + 1;
                $display("ERROR C[%0d][%0d]=%0d, want %0d", i, j, $signed(c_flat[32*(4*i + j) +: 32]), want);
            end
        end
    endtask

    task check_all_zero;
        integer i, j;
        begin
            for (i = 0; i < 4; i = i + 1)
                for (j = 0; j < 4; j = j + 1) check_c(i, j, 0);
        end
    endtask

    // one cycle of clear, as sa_ctrl gives it
    task clear_once;
        begin
            clr = 1; @(negedge clk);
            clr = 0;
        end
    endtask

    // a is sent into row pi at time pi and b into column pj at time pj, so they
    // reach PE(pi, pj) together and no other PE ever sees both
    task one_pair(input integer pi, input integer pj, input integer x, input integer y);
        integer t, i, j;
        begin
            clear_once;
            for (t = 0; t < 4; t = t + 1) begin
                a_west  = (t == pi) ? (x[7:0] << (8*pi)) : 32'd0;
                b_north = (t == pj) ? (y[7:0] << (8*pj)) : 32'd0;
                @(negedge clk);
            end
            a_west = 0; b_north = 0;
            repeat (10) @(negedge clk);
            for (i = 0; i < 4; i = i + 1)
                for (j = 0; j < 4; j = j + 1)
                    check_c(i, j, (i == pi && j == pj) ? x * y : 0);
        end
    endtask

