`timescale 1ns/1ps
// tb_slow_mem: main-memory latency model on its own.
// Checks: word write/read, byte strobes, exact latency, 4-word line read
// (consecutive beats, line-aligned), line write, busy, ignored request while
// busy, and that a read-only copy (WRITABLE = 0) ignores writes.
module tb_slow_mem;
    parameter L = 7;                      // memory latency (make unit TB=tb_slow_mem P="L=50")
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;
    integer cyc = 0;  always @(posedge clk) cyc <= cyc + 1;

    reg          req = 0, we = 0, line = 0;
    reg  [ 31:0] addr = 0, wdata = 0;
    reg  [  3:0] wstrb = 0;
    reg  [127:0] wline = 0;
    wire         busy, rvalid, wack, ro_rvalid;
    wire [ 31:0] rdata, ro_rdata;

    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(1)) dut (
        .clk(clk), .rst_n(rst_n), .req(req), .we(we), .line(line), .addr(addr),
        .wdata(wdata), .wstrb(wstrb), .wline(wline), .busy(busy),
        .rvalid(rvalid), .rdata(rdata), .wack(wack));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(0)) ro (
        .clk(clk), .rst_n(rst_n), .req(req), .we(we), .line(line), .addr(addr),
        .wdata(wdata), .wstrb(wstrb), .wline(wline), .busy(),
        .rvalid(ro_rvalid), .rdata(ro_rdata), .wack());

    integer errors = 0, t0, i;
    reg [31:0] got [0:3];

    task check(input cond, input [8*32-1:0] what);
        if (!cond) begin errors = errors + 1; $display("ERROR %0s (cycle %0d)", what, cyc); end
    endtask

    // issue one request; returns the cycle at which it was accepted in t0
    task issue(input w, input ln, input [31:0] a, input [31:0] d, input [3:0] s, input [127:0] wl);
        begin
            @(negedge clk);
            req = 1; we = w; line = ln; addr = a; wdata = d; wstrb = s; wline = wl;
            @(posedge clk); t0 = cyc + 1;
            @(negedge clk) req = 0;
        end
    endtask

    task wait_wack(input integer expect_cycles);
        begin
            while (!wack) @(negedge clk);
            check(cyc - t0 == expect_cycles, "write latency");
            if (cyc - t0 != expect_cycles) $display("  write took %0d cycles, expected %0d", cyc - t0, expect_cycles);
        end
    endtask

    task read_word(input [31:0] a, output [31:0] v);
        begin
            issue(0, 0, a, 0, 0, 0);
            while (!rvalid) @(negedge clk);
            check(cyc - t0 == L, "read latency = LATENCY");
            if (cyc - t0 != L) $display("  read took %0d cycles, expected %0d", cyc - t0, L);
            v = rdata;
            @(negedge clk);
            check(!rvalid && !busy, "single word read ends");
        end
    endtask

    reg [31:0] v;
    initial begin
        ro.mem[16] = 32'hCAFE_0000;
        repeat (2) @(negedge clk);
        rst_n = 1;

        // word write, then read back
        issue(1, 0, 32'h40, 32'h1234_5678, 4'hF, 0);
        check(busy, "busy after request");
        wait_wack(L);
        read_word(32'h40, v);
        check(v == 32'h1234_5678, "word write/read");

        // byte strobe: only byte 1 changes
        issue(1, 0, 32'h40, 32'h0000_BB00, 4'b0010, 0);  wait_wack(L);
        read_word(32'h40, v);
        check(v == 32'h1234_BB78, "byte strobe");

        // line write to 0x80..0x8F: 4 beats, wack after the last
        issue(1, 1, 32'h80, 0, 0, {32'hD3, 32'hD2, 32'hD1, 32'hD0});
        wait_wack(L + 3);

        // line read from inside the line (0x88): starts at the line start, 4 consecutive beats
        issue(0, 1, 32'h88, 0, 0, 0);
        while (!rvalid) @(negedge clk);
        check(cyc - t0 == L, "line read first beat after LATENCY");
        for (i = 0; i < 4; i = i + 1) begin
            check(rvalid, "line read beats are consecutive");
            got[i] = rdata;
            @(negedge clk);
        end
        check(!rvalid, "exactly 4 beats");
        check(got[0] == 32'hD0 && got[1] == 32'hD1 && got[2] == 32'hD2 && got[3] == 32'hD3, "line data in order");

        // a request while busy is ignored (needs an access that is still busy one cycle later)
        if (L >= 3) begin
            issue(0, 0, 32'h40, 0, 0, 0);
            @(negedge clk) req = 1; addr = 32'h80;        // second request during the access
            @(negedge clk) req = 0;
            while (!rvalid) @(negedge clk);
            check(rdata == 32'h1234_BB78, "first request served");
            repeat (L + 3) begin @(negedge clk); check(!rvalid, "request while busy ignored"); end
        end

        // read-only copy: the writes above did not change it
        check(ro.mem[16] == 32'hCAFE_0000, "WRITABLE=0 ignores writes");

        if (errors == 0) $display("PASS tb_slow_mem (latency %0d)", L);
        else             $display("FAIL tb_slow_mem errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_slow_mem timeout"); $finish; end
endmodule

