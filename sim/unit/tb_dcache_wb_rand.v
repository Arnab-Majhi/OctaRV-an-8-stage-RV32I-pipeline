`timescale 1ns/1ps
// tb_dcache_wb_rand: random stress test of the write-back D-cache + slow_mem.
// NOPS random loads and stores (sb/sh/sw with the core's lane replication and
// byte enables) to 5 regions that map onto the same cache lines (0x000, 0x400,
// 0x800, 0xC00 and 0x2000 with a 1 KB cache), so lines are evicted and written
// back all the time. Every load reaching MEM2 is compared with a reference
// memory; at the end every touched word is read back, which also checks the
// dirty lines still in the cache. Same MEM1/EX2 driver as tb_dcache_wb.
module tb_dcache_wb_rand;
    parameter L = 25, LINES = 64, NOPS = 2000, SEED = 1;
    localparam NREG = 5, NWORDS = 32;                          // 5 regions x 32 words (8 lines)
    localparam NTOT = NOPS + NREG * NWORDS;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    reg         cv = 0, cl = 0, cs = 0;  reg [31:0] ca = 0, cd = 0;  reg [3:0] cm = 0;
    reg         nv = 0, nl = 0, ns = 0;  reg [31:0] na = 0, nd = 0;  reg [3:0] nm = 0;
    wire        stall;
    wire        adv = rst_n && !stall;
    wire [31:0] rdata;
    wire         mreq, mwe, mline, mrvalid, mwack, ev_access, ev_miss, ev_wb;
    wire [ 31:0] maddr, mrdata;
    wire [127:0] mwline;

    dcache_wb #(.AW(14), .LINES(LINES)) dut (
        .clk(clk), .rst_n(rst_n), .valid(cv), .load(cl), .store(cs), .addr(ca), .wdata(cd), .wstrb(cm),
        .adv(adv), .next_addr(na), .stall(stall), .rdata(rdata),
        .mreq(mreq), .mwe(mwe), .mline(mline), .maddr(maddr), .mwline(mwline),
        .mrvalid(mrvalid), .mrdata(mrdata), .mwack(mwack),
        .ev_access(ev_access), .ev_miss(ev_miss), .ev_wb(ev_wb));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(1)) mem (
        .clk(clk), .rst_n(rst_n), .req(mreq), .we(mwe), .line(mline), .addr(maddr), .wdata(32'h0),
        .wstrb(4'h0), .wline(mwline), .busy(), .rvalid(mrvalid), .rdata(mrdata), .wack(mwack));

    reg [1:0]  k_op [0:NTOT-1];  reg [31:0] k_a [0:NTOT-1];  reg [31:0] k_d [0:NTOT-1];  reg [3:0] k_m [0:NTOT-1];
    reg [31:0] ref [0:4095];
    reg [31:0] base [0:NREG-1];
    integer    errors = 0, nxt = 0, loads = 0, stores = 0, misses = 0, wbs = 0, i, r, seed;

    reg        m2_ld = 0;  reg [31:0] m2_exp, m2_a;
    always @(posedge clk) if (adv) begin
        m2_ld <= cv && cl;  m2_a <= ca;  m2_exp <= ref[ca[13:2]];
        if (cv && cs) begin
            if (cm[0]) ref[ca[13:2]][ 7: 0] <= cd[ 7: 0];
            if (cm[1]) ref[ca[13:2]][15: 8] <= cd[15: 8];
            if (cm[2]) ref[ca[13:2]][23:16] <= cd[23:16];
            if (cm[3]) ref[ca[13:2]][31:24] <= cd[31:24];
        end
        {cv, cl, cs, ca, cd, cm} <= {nv, nl, ns, na, nd, nm};
        if (nxt < NTOT) begin
            nv <= 1; nl <= (k_op[nxt] == 1); ns <= (k_op[nxt] == 2);
            na <= k_a[nxt]; nd <= k_d[nxt]; nm <= k_m[nxt]; nxt <= nxt + 1;
        end else begin nv <= 0; nl <= 0; ns <= 0; end
    end

    reg adv_q = 0;  always @(posedge clk) adv_q <= adv;
    always @(negedge clk) if (adv_q && m2_ld) begin
        loads = loads + 1;
        if (rdata !== m2_exp) begin
            errors = errors + 1;
            if (errors <= 10) $display("ERROR load %h = %h, expected %h", m2_a, rdata, m2_exp);
        end
    end
    always @(posedge clk) begin if (ev_miss) misses = misses + 1; if (ev_wb) wbs = wbs + 1; end

    // one random access, formatted like the core's EX2 stage formats stores
    task make_op(input integer n);
        reg [31:0] a, d; integer size;
        begin
            a = base[$unsigned($random(seed)) % NREG] + ($unsigned($random(seed)) % (NWORDS * 4));
            d = $random(seed);
            if ($unsigned($random(seed)) % 2) begin            // load (the cache returns the whole word)
                k_op[n] = 1; k_a[n] = {a[31:2], 2'b00}; k_d[n] = 0; k_m[n] = 0;
            end else begin                                    // store: sb, sh or sw
                stores = stores + 1;
                size = $unsigned($random(seed)) % 3;
                k_op[n] = 2;
                case (size)
                    0: begin k_a[n] = a;                     k_d[n] = {4{d[7:0]}};  k_m[n] = 4'b0001 << a[1:0]; end
                    1: begin k_a[n] = {a[31:1], 1'b0};       k_d[n] = {2{d[15:0]}}; k_m[n] = a[1] ? 4'b1100 : 4'b0011; end
                    default: begin k_a[n] = {a[31:2], 2'b00}; k_d[n] = d;           k_m[n] = 4'b1111; end
                endcase
            end
        end
    endtask

    initial begin
        seed = SEED;
        base[0] = 32'h000; base[1] = 32'h400; base[2] = 32'h800; base[3] = 32'hC00; base[4] = 32'h2000;
        for (i = 0; i < 4096; i = i + 1) begin mem.mem[i] = 32'hA5000000 ^ (i * 32'h01010101); ref[i] = mem.mem[i]; end
        for (i = 0; i < NOPS; i = i + 1) make_op(i);
        // final read-back of every word of every region
        for (r = 0; r < NREG; r = r + 1)
            for (i = 0; i < NWORDS; i = i + 1) begin
                k_op[NOPS + r * NWORDS + i] = 1; k_a[NOPS + r * NWORDS + i] = base[r] + 4 * i;
                k_d[NOPS + r * NWORDS + i] = 0;  k_m[NOPS + r * NWORDS + i] = 0;
            end
        repeat (2) @(negedge clk);
        rst_n = 1;
        wait (nxt == NTOT);
        repeat (300) @(negedge clk);

        if (loads < NOPS / 3 + NREG * NWORDS) begin errors = errors + 1; $display("ERROR only %0d loads checked", loads); end
        if (wbs == 0) begin errors = errors + 1; $display("ERROR no dirty write-back happened: the test did not stress evictions"); end
        if (errors == 0) $display("PASS tb_dcache_wb_rand (%0d loads checked, %0d stores, %0d misses, %0d write-backs, seed %0d)",
                                  loads, stores, misses, wbs, SEED);
        else             $display("FAIL tb_dcache_wb_rand errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #50_000_000; $display("FAIL tb_dcache_wb_rand timeout"); $finish; end
endmodule
