`timescale 1ns/1ps
// tb_dport: on-chip data port (dport_tcm) on its own.
// Checks: sw, sh (both halves), sb (all 4 lanes) with replicated data as the
// core sends it, loads return the whole word in MEM2, a store without adv does
// not write, store -> load of the same word, and the hold register keeps the
// MEM2 word while the pipeline is stalled.
module tb_dport;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    reg         valid = 0, load = 0, store = 0, adv = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [ 3:0] wstrb = 0;
    wire        stall;
    wire [31:0] rdata;

    dport_tcm #(.AW(14)) dut (.clk(clk), .rst_n(rst_n), .valid(valid), .load(load), .store(store),
        .addr(addr), .wdata(wdata), .wstrb(wstrb), .adv(adv), .stall(stall), .rdata(rdata));

    integer errors = 0;
    task check(input cond, input [8*36-1:0] what);
        if (!cond) begin errors = errors + 1; $display("ERROR %0s rdata=%h", what, rdata); end
    endtask

    // one MEM1 access that moves to MEM2 at the next edge
    task st(input [31:0] a, input [31:0] d, input [3:0] s);
        begin @(negedge clk); valid = 1; store = 1; load = 0; adv = 1; addr = a; wdata = d; wstrb = s; end
    endtask
    task ld(input [31:0] a);
        begin @(negedge clk); valid = 1; load = 1; store = 0; adv = 1; addr = a; wstrb = 0; end
    endtask
    task idle;
        begin @(negedge clk); valid = 0; load = 0; store = 0; adv = 1; end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;

        st(32'h20, 32'h1122_3344, 4'hF);  ld(32'h20);  idle;  check(rdata == 32'h1122_3344, "sw then lw");
        st(32'h24, {2{16'hBEEF}}, 4'b1100); idle;  // sh upper half
        st(32'h24, {2{16'h1234}}, 4'b0011); ld(32'h24);  idle;  check(rdata == 32'hBEEF_1234, "sh both halves");
        st(32'h28, {4{8'hA1}}, 4'b0001);  st(32'h29, {4{8'hB2}}, 4'b0010);
        st(32'h2A, {4{8'hC3}}, 4'b0100);  st(32'h2B, {4{8'hD4}}, 4'b1000);
        ld(32'h28);  idle;  check(rdata == 32'hD4C3_B2A1, "sb all 4 lanes");

        // a store without adv (pipeline stalled) must not write
        @(negedge clk); valid = 1; store = 1; adv = 0; addr = 32'h20; wdata = 32'hFFFF_FFFF; wstrb = 4'hF;
        @(negedge clk); valid = 0; store = 0;
        ld(32'h20);  idle;  check(rdata == 32'h1122_3344, "no write without adv");

        // hold: load 0x24, then stall 3 cycles while the address changes
        ld(32'h24);
        @(negedge clk); adv = 0; valid = 1; load = 1; addr = 32'h28;   // next access waits in MEM1
        check(rdata == 32'hBEEF_1234, "MEM2 word after load");
        repeat (3) begin @(negedge clk); check(rdata == 32'hBEEF_1234, "MEM2 word held during stall"); end
        adv = 1;
        @(negedge clk); valid = 0; load = 0;
        check(rdata == 32'hD4C3_B2A1, "next load after stall");

        check(stall === 1'b0, "never stalls");
        if (errors == 0) $display("PASS tb_dport");
        else             $display("FAIL tb_dport errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_dport timeout"); $finish; end
endmodule
