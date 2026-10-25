`timescale 1ns/1ps
// tb_icache: L1 instruction cache + slow_mem, without the core.
// A small IF1/IF2 model fetches PC lists (adv = !stall, as in core8).
// Checks: every instruction reaching IF2 is the right word; cold misses only
// once per 16-byte line; a second pass over the same code never misses;
// a conflicting line (same index, other tag) evicts and is refetched;
// no memory request while redirect is high; miss penalty is reported.
module tb_icache;

    parameter L = 25, LINES = 64;         // latency and cache size (P="L=50 LINES=256")
    localparam CONFLICT = (LINES * 16 <= 1024);   // 0x000 and 0x400 share a line
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    reg  [31:0] pc = 0;
    reg         run = 0, redirect = 0;
    wire        stall;
    wire        adv = run && !stall;
    wire [31:0] instr;
    wire        mreq, mrvalid, ev_access, ev_miss;
    wire [31:0] maddr, mrdata;

    icache #(.AW(14), .LINES(LINES)) dut (
        .clk(clk), .rst_n(rst_n), .pc(pc), .adv(adv), .redirect(redirect), .stall(stall), .instr(instr),
        .mreq(mreq), .maddr(maddr), .mrvalid(mrvalid), .mrdata(mrdata), .ev_access(ev_access), .ev_miss(ev_miss));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(0)) mem (
        .clk(clk), .rst_n(rst_n), .req(mreq), .we(1'b0), .line(1'b1), .addr(maddr), .wdata(32'h0),
        .wstrb(4'h0), .wline(128'h0), .busy(), .rvalid(mrvalid), .rdata(mrdata), .wack());

    function [31:0] word(input [31:0] a); word = 32'h1000_0000 | a[13:2]; endfunction

    integer errors = 0, misses = 0, fetched = 0, i, k, stall_cyc = 0;
    reg [31:0] if2_pc;
    reg        if2_v = 0;

    always @(posedge clk) begin
        if (adv) begin if2_pc <= pc; if2_v <= 1; fetched = fetched + 1; end
        if (ev_miss) misses = misses + 1;
        if (run && stall) stall_cyc = stall_cyc + 1;
    end
    always @(negedge clk) if (if2_v && instr !== word(if2_pc)) begin
        errors = errors + 1;
        $display("ERROR IF2 pc=%h instr=%h expected %h", if2_pc, instr, word(if2_pc));
    end

    // fetch n sequential words from start, waiting through misses
    task fetch(input [31:0] start, input integer n);
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(negedge clk); pc = start + 4*k; run = 1;
                while (stall) @(negedge clk);
            end
            @(negedge clk) run = 0;
        end
    endtask

    task check(input cond, input [8*40-1:0] what);
        if (!cond) begin errors = errors + 1; $display("ERROR %0s", what); end
    endtask

    integer m0, s0;
    initial begin
        for (i = 0; i < 4096; i = i + 1) mem.mem[i] = 32'h1000_0000 | i;
        repeat (2) @(negedge clk);
        rst_n = 1;

        // pass 1 over 64 bytes = 4 lines: 4 cold misses
        s0 = stall_cyc;
        fetch(32'h000, 16);
        check(misses == 4, "4 cold misses for 4 lines");
        $display("  cold miss: %0d stall cycles per line (latency %0d)", (stall_cyc - s0) / 4, L);

        // pass 2 over the same code: all hits
        m0 = misses; s0 = stall_cyc;
        fetch(32'h000, 16);
        check(misses == m0 && stall_cyc == s0, "second pass: no miss, no stall");

        // 0x400 has the same index as 0x000 (1 KB cache) but another tag
        m0 = misses;
        fetch(32'h400, 4);  check(misses == m0 + 1, "new line 0x400 misses");
        fetch(32'h000, 4);  check(misses == m0 + 1 + CONFLICT, CONFLICT ? "evicted line misses again" : "no conflict in a big cache");
        fetch(32'h010, 4);  check(misses == m0 + 1 + CONFLICT, "neighbour line still cached");

        // redirect: a missing PC must not start a refill while redirect is high
        @(negedge clk); pc = 32'h800; redirect = 1; run = 0;
        repeat (3) begin @(negedge clk); check(!mreq && !dut.busy, "no refill during redirect"); end
        redirect = 0;
        fetch(32'h800, 2);
        check(misses == m0 + 2 + CONFLICT, "refill starts after redirect");

        repeat (4) @(negedge clk);
        if (errors == 0) $display("PASS tb_icache (%0d instructions checked, %0d misses)", fetched, misses);
        else             $display("FAIL tb_icache errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_icache timeout"); $finish; end
endmodule
