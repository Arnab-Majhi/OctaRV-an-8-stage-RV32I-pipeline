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
