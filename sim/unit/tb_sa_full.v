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

