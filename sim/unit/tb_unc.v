`timescale 1ns/1ps
// tb_unc: uncached ports (iport_unc, dport_unc) + slow_mem, without the core.
// Checks: fetched instructions are correct, every fetch and every load/store
// waits for main memory (about LATENCY cycles), a store reaches memory, and a
// load after it returns the new value.
module tb_unc;
    localparam L = 10;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    // ---- instruction side --------------------------------------------------
    reg  [31:0] pc = 0;
    reg         run = 0;
    wire        i_stall;
    wire        i_adv = run && !i_stall;
    wire [31:0] instr;
    wire        imreq, imrvalid;
    wire [31:0] imaddr, imrdata;
    iport_unc #(.AW(14)) ip (
        .clk(clk), .rst_n(rst_n), .pc(pc), .adv(i_adv), .redirect(1'b0), .stall(i_stall), .instr(instr),
        .mreq(imreq), .maddr(imaddr), .mrvalid(imrvalid), .mrdata(imrdata));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(0)) imem (
        .clk(clk), .rst_n(rst_n), .req(imreq), .we(1'b0), .line(1'b0), .addr(imaddr), .wdata(32'h0),
        .wstrb(4'h0), .wline(128'h0), .busy(), .rvalid(imrvalid), .rdata(imrdata), .wack());

    // ---- data side ---------------------------------------------------------
    reg         valid = 0, load = 0, store = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [ 3:0] wstrb = 0;
    wire        d_stall;
    wire        d_adv = rst_n && !d_stall;
    wire [31:0] rdata;
    wire        dmreq, dmwe, dmrvalid, dmwack;
    wire [31:0] dmaddr, dmwdata, dmrdata;
    wire [ 3:0] dmwstrb;
    dport_unc #(.AW(14)) dp (
        .clk(clk), .rst_n(rst_n), .valid(valid), .load(load), .store(store), .addr(addr), .wdata(wdata),
        .wstrb(wstrb), .adv(d_adv), .stall(d_stall), .rdata(rdata),
        .mreq(dmreq), .mwe(dmwe), .maddr(dmaddr), .mwdata(dmwdata), .mwstrb(dmwstrb),
        .mrvalid(dmrvalid), .mrdata(dmrdata), .mwack(dmwack));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(1)) dmem (
        .clk(clk), .rst_n(rst_n), .req(dmreq), .we(dmwe), .line(1'b0), .addr(dmaddr), .wdata(dmwdata),
        .wstrb(dmwstrb), .wline(128'h0), .busy(), .rvalid(dmrvalid), .rdata(dmrdata), .wack(dmwack));

    integer errors = 0, i, k, t, ichecks = 0;
    integer cyc = 0;  always @(posedge clk) cyc <= cyc + 1;
    task check(input cond, input [8*40-1:0] what);
        if (!cond) begin errors = errors + 1; $display("ERROR %0s (cycle %0d)", what, cyc); end
    endtask

    reg [31:0] if2_pc;  reg if2_v = 0;
    always @(posedge clk) if (i_adv) begin if2_pc <= pc; if2_v <= 1; end
    always @(negedge clk) if (if2_v) begin
        ichecks = ichecks + 1;
        if (instr !== (32'h7000_0000 | if2_pc[13:2])) begin
            errors = errors + 1; $display("ERROR IF2 pc=%h instr=%h", if2_pc, instr);
        end
    end

    // one data access in MEM1; returns the stall length in t
    task access(input ld, input [31:0] a, input [31:0] d, input [3:0] s);
        begin
            @(negedge clk); valid = 1; load = ld; store = !ld; addr = a; wdata = d; wstrb = s;
            t = 0;
            #1 while (d_stall) begin @(negedge clk); t = t + 1; end
            @(negedge clk); valid = 0; load = 0; store = 0;           // moved to MEM2 at this edge
        end
    endtask

    initial begin
        for (i = 0; i < 4096; i = i + 1) begin imem.mem[i] = 32'h7000_0000 | i; dmem.mem[i] = 32'h6000_0000 | i; end
        repeat (2) @(negedge clk);
        rst_n = 1;

        // fetch 6 instructions, each one waits for main memory
        for (k = 0; k < 6; k = k + 1) begin
            @(negedge clk); pc = 4*k + 32'h40; run = 1;
            t = 0;
            while (i_stall) begin @(negedge clk); t = t + 1; end
            if (k > 0) check(t >= L, "every fetch waits for memory");
        end
        @(negedge clk) run = 0;

        // data: load, store, load back
        access(1, 32'h80, 0, 0);
        check(rdata == 32'h6000_0020, "uncached load");
        check(t >= L, "load waits for memory");
        access(0, 32'h80, 32'h1357_9BDF, 4'hF);
        check(t >= L, "store waits for memory");
        check(dmem.mem[32'h80 >> 2] == 32'h1357_9BDF, "store reached memory");
        access(1, 32'h80, 0, 0);
        check(rdata == 32'h1357_9BDF, "load after store");

        if (errors == 0) $display("PASS tb_unc (%0d IF2 checks, latency %0d)", ichecks, L);
        else             $display("FAIL tb_unc errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_unc timeout"); $finish; end
endmodule
