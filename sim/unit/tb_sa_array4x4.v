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

    // whole matrix: at count t, row i gets A[i][t-i] and column j gets B[t-j][j]
    task one_matrix;
        integer t, i, j, k, want, last;
        reg signed [7:0] ea, eb;
        begin
            clear_once;
            for (t = 0; t <= 6; t = t + 1) begin
                for (i = 0; i < 4; i = i + 1) begin
                    k = t - i;
                    a_west[8*i +: 8]  = (k >= 0 && k < 4) ? af[8*(4*i + k) +: 8] : 8'h00;
                    b_north[8*i +: 8] = (k >= 0 && k < 4) ? bf[8*(4*k + i) +: 8] : 8'h00;
                end
                @(negedge clk);
            end
            // the last pair entered on the edge just passed: 3 edges to reach
            // PE(3,3) in all, then 1 for the product and 1 for the sum
            a_west = 0; b_north = 0;
            repeat (3) @(negedge clk);
            last = 0;
            for (k = 0; k < 4; k = k + 1) begin
                ea = af[8*(4*3 + k) +: 8];
                eb = bf[8*(4*k + 3) +: 8];
                last = last + ea * eb;
            end
            ea = af[8*(4*3 + 3) +: 8];
            eb = bf[8*(4*3 + 3) +: 8];
            if (ea * eb != 0) begin              // one edge early: PE(3,3) must not be finished
                checks = checks + 1;
                if ($signed(c_flat[32*15 +: 32]) === last) begin
                    errors = errors + 1;
                    $display("ERROR matrix %0d: C[3][3] finished one cycle early", matrices);
                end
            end
            @(negedge clk);
            for (t = 0; t < 2; t = t + 1) begin  // complete now, and still the same later
                for (i = 0; i < 4; i = i + 1)
                    for (j = 0; j < 4; j = j + 1) begin
                        want = 0;
                        for (k = 0; k < 4; k = k + 1) begin
                            ea = af[8*(4*i + k) +: 8];
                            eb = bf[8*(4*k + j) +: 8];
                            want = want + ea * eb;
                        end
                        check_c(i, j, want);
                    end
                repeat (20) @(negedge clk);
            end
            matrices = matrices + 1;
        end
    endtask

    localparam [127:0] IDENT = 128'h01000000_00010000_00000100_00000001;
    localparam [127:0] M1    = 128'h0E_F3_0C_F5_08_07_06_05_C0_40_80_7F_FC_03_FE_01;
    localparam [127:0] M2    = 128'h04_03_02_01_80_7F_80_7F_B0_46_C4_32_06_F9_08_F7;
    integer pi, pj, r, seed = 32'h15A4;
    initial begin
        repeat (12) @(negedge clk);     // zeros flush the PE registers while clr is high
        clr = 0;
        repeat (3) @(negedge clk);
        check_all_zero;

        for (pi = 0; pi < 4; pi = pi + 1)
            for (pj = 0; pj < 4; pj = pj + 1) begin
                one_pair(pi, pj, 7 + pi, -(3 + pj));
                one_pair(pi, pj, -128, -128);
            end

        af = IDENT;       bf = M2;           one_matrix;
        af = M1;          bf = IDENT;        one_matrix;
        af = M1;          bf = 0;            one_matrix;
        af = {16{8'h80}}; bf = {16{8'h80}};  one_matrix;
        af = {16{8'h80}}; bf = {16{8'h7F}};  one_matrix;
        af = M1;          bf = M2;           one_matrix;
        af = M2;          bf = M1;           one_matrix;
        for (r = 0; r < 20; r = r + 1) begin
            af = {$random(seed), $random(seed), $random(seed), $random(seed)};
            bf = {$random(seed), $random(seed), $random(seed), $random(seed)};
            one_matrix;
        end

        clear_once;                     // one clear empties all 16 PEs
        @(negedge clk);
        check_all_zero;

        if (errors == 0) $display("PASS tb_sa_array4x4 (%0d matrices, %0d checks)", matrices, checks);
        else             $display("FAIL tb_sa_array4x4 errors=%0d", errors);
        $finish;
    end

    initial begin
        #1000000 $display("FAIL tb_sa_array4x4 timeout"); $finish;
    end
endmodule
