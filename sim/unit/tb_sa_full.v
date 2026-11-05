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
