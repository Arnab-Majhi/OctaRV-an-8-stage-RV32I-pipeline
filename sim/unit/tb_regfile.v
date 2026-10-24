`timescale 1ns/1ps
module tb_regfile;
    reg clk = 0;  always #5 clk = ~clk;
    reg we = 0;  reg [4:0] waddr = 0, ra1 = 0, ra2 = 0;  reg [31:0] wdata = 0;
    wire [31:0] rd1, rd2;
    regfile dut (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                 .raddr1(ra1), .rdata1(rd1), .raddr2(ra2), .rdata2(rd2));
    integer i, errors = 0;
    initial begin
        // write x0..x31 with a pattern
        for (i = 0; i < 32; i = i + 1) begin
            @(negedge clk) we = 1; waddr = i; wdata = 32'hA5000000 + i;
        end
        @(negedge clk) we = 0;
        // read back on both ports (asynchronous read: value is there at once)
        for (i = 0; i < 32; i = i + 1) begin
            ra1 = i; ra2 = 31 - i; #1;
            if (rd1 !== 32'hA5000000 + i)        begin errors = errors + 1; $display("port1 x%0d = %h", i, rd1); end
            if (rd2 !== 32'hA5000000 + 31 - i)   begin errors = errors + 1; $display("port2 x%0d = %h", 31-i, rd2); end
        end
        if (errors == 0) $display("PASS tb_regfile");
        else             $display("FAIL tb_regfile errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_regfile timeout"); $finish; end
endmodule
