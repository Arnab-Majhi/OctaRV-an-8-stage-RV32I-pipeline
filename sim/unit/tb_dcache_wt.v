`timescale 1ns/1ps
// tb_dcache_wt: write-through, no-write-allocate L1 data cache (dcache, used
// with DC_WB = 0) + slow_mem, without the core. Same MEM1 model and reference
// memory as tb_dcache_wb.
// Checks: load miss refill, store hit updates the cache, store miss does not
// allocate, a load after a buffered store waits for the buffer to drain and
// sees the new value, a full write buffer stalls, and at the end every store
// has reached main memory.
module tb_dcache_wt;
    localparam L = 25, N = 12;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    reg         cv = 0, cl = 0, cs = 0;  reg [31:0] ca = 0, cd = 0;  reg [3:0] cm = 0;
    reg         nv = 0, nl = 0, ns = 0;  reg [31:0] na = 0, nd = 0;  reg [3:0] nm = 0;
    wire        stall;
    wire        adv = rst_n && !stall;
    wire [31:0] rdata;

    wire        mreq, mwe, mline, mrvalid, mwack, ev_access, ev_miss;
    wire [31:0] maddr, mwdata, mrdata;
    wire [ 3:0] mwstrb;

    dcache #(.AW(14), .LINES(64)) dut (
        .clk(clk), .rst_n(rst_n), .valid(cv), .load(cl), .store(cs), .addr(ca), .wdata(cd), .wstrb(cm),
        .adv(adv), .stall(stall), .rdata(rdata),
        .mreq(mreq), .mwe(mwe), .mline(mline), .maddr(maddr), .mwdata(mwdata), .mwstrb(mwstrb),
        .mrvalid(mrvalid), .mrdata(mrdata), .mwack(mwack), .ev_access(ev_access), .ev_miss(ev_miss));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(1)) mem (
        .clk(clk), .rst_n(rst_n), .req(mreq), .we(mwe), .line(mline), .addr(maddr), .wdata(mwdata),
        .wstrb(mwstrb), .wline(128'h0), .busy(), .rvalid(mrvalid), .rdata(mrdata), .wack(mwack));

    reg [1:0]  k_op [0:N-1];  reg [31:0] k_a [0:N-1];  reg [31:0] k_d [0:N-1];  reg [3:0] k_m [0:N-1];
    reg [31:0] ref [0:4095];
    integer    errors = 0, nxt = 0, loads = 0, misses = 0, st_stall = 0, i;

    reg        m2_ld = 0;  reg [31:0] m2_exp, m2_a;
    always @(posedge clk) if (adv) begin
        m2_ld <= cv && cl;
        m2_a  <= ca;
        m2_exp <= ref[ca[13:2]];
        if (cv && cs) begin
            if (cm[0]) ref[ca[13:2]][ 7: 0] <= cd[ 7: 0];
            if (cm[1]) ref[ca[13:2]][15: 8] <= cd[15: 8];
            if (cm[2]) ref[ca[13:2]][23:16] <= cd[23:16];
            if (cm[3]) ref[ca[13:2]][31:24] <= cd[31:24];
        end
        {cv, cl, cs, ca, cd, cm} <= {nv, nl, ns, na, nd, nm};
        if (nxt < N) begin
            nv <= 1; nl <= (k_op[nxt] == 1); ns <= (k_op[nxt] == 2);
            na <= k_a[nxt]; nd <= k_d[nxt]; nm <= k_m[nxt];
            nxt <= nxt + 1;
        end else begin
            nv <= 0; nl <= 0; ns <= 0;
        end
    end

    reg adv_q = 0;  always @(posedge clk) adv_q <= adv;
    always @(negedge clk) if (adv_q && m2_ld) begin
        loads = loads + 1;
        if (rdata !== m2_exp) begin
            errors = errors + 1;
            $display("ERROR load %h = %h, expected %h", m2_a, rdata, m2_exp);
        end
    end

    always @(posedge clk) begin
        if (ev_miss) misses = misses + 1;
        if (stall && cv && cs) st_stall = st_stall + 1;
    end

    task add(input integer n, input [1:0] op, input [31:0] a, input [31:0] d, input [3:0] m);
        begin k_op[n] = op; k_a[n] = a; k_d[n] = d; k_m[n] = m; end
    endtask
    task check(input cond, input [8*44-1:0] what);
        if (!cond) begin errors = errors + 1; $display("ERROR %0s", what); end
    endtask

    initial begin
        for (i = 0; i < 4096; i = i + 1) begin mem.mem[i] = 32'hE000_0000 | i; ref[i] = 32'hE000_0000 | i; end
        add( 0, 1, 32'h000, 0, 0);                          // load miss: refill line 0
        add( 1, 2, 32'h004, 32'hAAAA_0001, 4'hF);           // store hit: cache + write buffer
        add( 2, 1, 32'h004, 0, 0);                          // hit, new value from the cache
        add( 3, 2, 32'h900, 32'hBBBB_0002, 4'hF);           // store miss: buffer only, no allocate
        add( 4, 1, 32'h900, 0, 0);                          // miss: waits for the buffer, then refills
        add( 5, 2, 32'h010, 32'h0000_0010, 4'hF);           // 5 back-to-back stores fill the
        add( 6, 2, 32'h014, 32'h0000_0014, 4'hF);           // 4-entry buffer -> store stall
        add( 7, 2, 32'h018, 32'h0000_0018, 4'hF);
        add( 8, 2, 32'h01C, 32'h0000_001C, 4'hF);
        add( 9, 2, 32'h020, 32'h0000_0020, 4'hF);
        add(10, 1, 32'h018, 0, 0);                          // line 1 not cached (no allocate): waits for the drain
        add(11, 1, 32'h020, 0, 0);                          // line 2: same
        repeat (2) @(negedge clk);
        rst_n = 1;
        wait (nxt == N);
        repeat (600) @(negedge clk);

        check(loads == 5, "all 5 loads checked");
        check(st_stall > 0, "full write buffer stalls a store");
        check(dut.wb_n == 0, "write buffer drained at the end");
        check(mem.mem[32'h004 >> 2] == 32'hAAAA_0001, "store hit written through");
        check(mem.mem[32'h900 >> 2] == 32'hBBBB_0002, "store miss written through");
        for (i = 0; i < 5; i = i + 1)
            check(mem.mem[(32'h010 >> 2) + i] == 32'h10 + 4*i, "burst of stores written through");

        if (errors == 0) $display("PASS tb_dcache_wt (%0d loads, %0d misses, %0d store-stall cycles)", loads, misses, st_stall);
        else             $display("FAIL tb_dcache_wt errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_dcache_wt timeout"); $finish; end
endmodule
