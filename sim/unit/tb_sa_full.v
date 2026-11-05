`timescale 1ns/1ps
// tb_sa_full: random and extreme matrices through the register interface, all 16
// results bit-exact against the plain formula in this testbench, using stores and
// loads as the CPU does them. N random matrices (default 100, parameter N).
module tb_sa_full;
    parameter N = 100;
    parameter SEED = 1;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0, valid = 0, store = 0;
    reg [7:0] addr = 0;
    reg [31:0] wdata = 0;
    reg [3:0] wstrb = 0;
    wire [31:0] rdata;
    sa_mmio dut (.clk(clk), .rst_n(rst_n), .valid(valid), .store(store), .addr(addr), .wdata(wdata),
                 .wstrb(wstrb), .adv(1'b1), .rdata(rdata), .cycles(), .user());

    integer errors = 0, runs = 0, seed = SEED;
    reg signed [7:0] A [0:3][0:3];
    reg signed [7:0] B [0:3][0:3];

    task wr; input [7:0] a; input [31:0] d;
        begin
            @(negedge clk) valid = 1; store = 1; addr = a; wdata = d; wstrb = 4'hF;
            @(negedge clk) valid = 0; store = 0; wstrb = 0;
        end
    endtask

    task rd; input [7:0] a;
        begin
            @(negedge clk) valid = 1; store = 0; addr = a;
            @(negedge clk) valid = 0;
        end
    endtask

    task run_one;
        integer i, j, k, want;
        begin
            for (i = 0; i < 4; i = i + 1) begin
                wr(8'h10 + 4*i, {A[i][3], A[i][2], A[i][1], A[i][0]});
                wr(8'h20 + 4*i, {B[i][3], B[i][2], B[i][1], B[i][0]});
            end
            wr(8'h00, 32'h1);
            rd(8'h04);
            while (!rdata[0]) rd(8'h04);
            for (i = 0; i < 4; i = i + 1)
                for (j = 0; j < 4; j = j + 1) begin
                    want = 0;
                    for (k = 0; k < 4; k = k + 1) want = want + A[i][k] * B[k][j];
                    rd(8'h40 + 16*i + 4*j);
                    if ($signed(rdata) !== want) begin
                        errors = errors + 1;
                        $display("ERROR matrix %0d C[%0d][%0d]=%0d, want %0d", runs, i, j, $signed(rdata), want);
                    end
                end
            runs = runs + 1;
        end
    endtask

    integer ii, jj, x, y, n;
    integer ext [0:4];
    initial begin
        ext[0] = -128; ext[1] = 127; ext[2] = 0; ext[3] = 1; ext[4] = -1;
        repeat (12) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        for (x = 0; x < 5; x = x + 1)
            for (y = 0; y < 5; y = y + 1) begin
                for (ii = 0; ii < 4; ii = ii + 1)
                    for (jj = 0; jj < 4; jj = jj + 1) begin A[ii][jj] = ext[x]; B[ii][jj] = ext[y]; end
                run_one;
            end
        for (n = 0; n < N; n = n + 1) begin
            for (ii = 0; ii < 4; ii = ii + 1)
                for (jj = 0; jj < 4; jj = jj + 1) begin A[ii][jj] = $random(seed); B[ii][jj] = $random(seed); end
            run_one;
        end

        if (errors == 0) $display("PASS tb_sa_full (%0d matrices, %0d results checked)", runs, runs * 16);
        else             $display("FAIL tb_sa_full errors=%0d", errors);
        $finish;
    end

    initial begin
        #100000000 $display("FAIL tb_sa_full timeout"); $finish;
    end
endmodule
