`timescale 1ns/1ps
// tb_sa_top: control + array with chosen matrices: I x B = B, A x I = A, A x 0 = 0,
// all ones, all -128, a matrix that is not symmetric. Checks the results in
// order, the drain, busy/done, the cycle count, and START ignored while busy.
module tb_sa_top;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0, start = 0;
    reg  [127:0] af = 0, bf = 0;
    wire busy, done, c_we;
    wire [31:0] cycles, c_data;
    wire [3:0] c_idx;
    sa_top dut (.clk(clk), .rst_n(rst_n), .start(start), .a_flat(af), .b_flat(bf),
                .busy(busy), .done(done), .cycles(cycles), .c_we(c_we), .c_idx(c_idx), .c_data(c_data));

    integer errors = 0, runs = 0;
    reg [31:0] got [0:15];
    integer ndrain = 0;
    always @(posedge clk) if (c_we) begin
        got[c_idx] <= c_data;
        if (c_idx !== ndrain[3:0]) begin
            errors = errors + 1;
            $display("ERROR drain order: index %0d at position %0d", c_idx, ndrain);
        end
        ndrain <= ndrain + 1;
    end

