`timescale 1ns/1ps
// 32 x 32 register file, 2 async read ports, 1 sync write port.
// No reset, so Vivado maps it to distributed RAM (LUTRAM) instead of
// 1024 flip-flops; core8 clears it with a 32-cycle init sweep after reset.
module regfile (
    input             clk,
    input             we,
    input      [ 4:0] waddr,
    input      [31:0] wdata,
    input      [ 4:0] raddr1,
    output     [31:0] rdata1,
    input      [ 4:0] raddr2,
    output     [31:0] rdata2
);
    (* ram_style = "distributed" *) reg [31:0] rf [0:31];

    integer i;
    initial for (i = 0; i < 32; i = i + 1) rf[i] = 32'h0;

    always @(posedge clk)
        if (we) rf[waddr] <= wdata;

    assign rdata1 = rf[raddr1];
    assign rdata2 = rf[raddr2];
endmodule
