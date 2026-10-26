`timescale 1ns/1ps
// tb_dcache_wb: write-back, write-allocate L1 data cache + slow_mem, without
// the core. A MEM1/EX2 model plays a list of loads and stores; next_addr is
// the access behind the one in MEM1 (as in core8). A reference memory gives
// the expected value of every load reaching MEM2.
// Checks: cold miss, hits, store hit + dirty, byte store, dirty eviction
// written back to memory, refill after eviction, store miss allocates,
// miss / write-back event counts, memory contents at the end, miss penalties.
module tb_dcache_wb;

    parameter  L = 25, LINES = 64;        // latency and cache size (P="L=50 LINES=256")
    localparam N = 13;
    localparam CONFLICT = (LINES * 16 <= 1024);   // 0x000/0x400 and 0x810/0xC10 share lines
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    // MEM1 (current) and EX2 (next) accesses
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

    // access list: kind 1 = load, 2 = store
    reg [1:0]  k_op [0:N-1];  reg [31:0] k_a [0:N-1];  reg [31:0] k_d [0:N-1];  reg [3:0] k_m [0:N-1];
    reg [31:0] ref [0:4095];
    integer    errors = 0, nxt = 0, loads = 0, misses = 0, wbs = 0, i;
    integer    run_len = 0, nruns = 0;
    integer    runs [0:15];

    // pipeline model: at every advancing edge EX2 -> MEM1 -> MEM2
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

    // check each load once, right after it reached MEM2
    reg adv_q = 0;  always @(posedge clk) adv_q <= adv;
    always @(negedge clk) if (adv_q && m2_ld) begin
        loads = loads + 1;
        if (rdata !== m2_exp) begin
            errors = errors + 1;
            $display("ERROR load %h = %h, expected %h", m2_a, rdata, m2_exp);
        end
    end

    // events and stall lengths
    always @(posedge clk) begin
        if (ev_miss) misses = misses + 1;
        if (ev_wb)   wbs    = wbs + 1;
        if (stall) run_len = run_len + 1;
        else if (run_len != 0) begin runs[nruns] = run_len; nruns = nruns + 1; run_len = 0; end
    end

    task add(input integer n, input [1:0] op, input [31:0] a, input [31:0] d, input [3:0] m);
        begin k_op[n] = op; k_a[n] = a; k_d[n] = d; k_m[n] = m; end
    endtask
    task check(input cond, input [8*40-1:0] what);
        if (!cond) begin errors = errors + 1; $display("ERROR %0s", what); end
    endtask

    initial begin
        for (i = 0; i < 4096; i = i + 1) begin mem.mem[i] = 32'hD000_0000 | i; ref[i] = 32'hD000_0000 | i; end
        //        op  address      data          strobes
        add( 0, 1, 32'h000, 0, 0);                         // cold miss (clean)
        add( 1, 1, 32'h004, 0, 0);                         // hit
        add( 2, 2, 32'h008, 32'h1111_2222, 4'hF);          // store hit -> line 0 dirty
        add( 3, 1, 32'h008, 0, 0);                         // reads the new value
        add( 4, 2, 32'h009, {4{8'hAB}}, 4'b0010);          // sb into byte 1
        add( 5, 1, 32'h008, 0, 0);
        add( 6, 1, 32'h400, 0, 0);                         // same index, other tag: dirty victim written back
        add( 7, 1, 32'h008, 0, 0);                         // miss again: refill must bring the stored value back
        add( 8, 2, 32'h810, 32'h5566_7788, 4'hF);          // store miss: write-allocate
        add( 9, 1, 32'h810, 0, 0);
        add(10, 1, 32'h814, 0, 0);                         // rest of the allocated line
        add(11, 1, 32'hC10, 0, 0);                         // evicts dirty line 0x810
        add(12, 1, 32'h810, 0, 0);                         // refill from memory
        repeat (2) @(negedge clk);
        rst_n = 1;
        wait (nxt == N);
        repeat (400) @(negedge clk);

        check(loads == 10, "all 10 loads checked");
        if (CONFLICT) begin
            check(misses == 6, "6 misses (0x000, 0x400, 0x008, 0x810, 0xC10, 0x810)");
            check(wbs == 2, "2 dirty write-backs");
            check(mem.mem[32'h008 >> 2] == 32'h1111_AB22, "written-back word in memory");
            check(mem.mem[32'h810 >> 2] == 32'h5566_7788, "allocated store written back");
        end else begin                                   // big cache: no conflicts, nothing evicted
            check(misses == 4, "4 misses (0x000, 0x400, 0x810, 0xC10)");
            check(wbs == 0, "no write-back");
        end
        // stall runs in order: op 0 (clean), op 6 (dirty victim), op 7 (clean), ...
        check(runs[0] == L + 6, "clean miss penalty = LATENCY + 6");
        if (CONFLICT) begin
            $display("  stall runs (cycles): clean miss %0d, dirty miss %0d (latency %0d)", runs[0], runs[1], L);
            check(runs[2] == runs[0], "every clean miss costs the same");
            check(runs[1] > runs[0] + L, "dirty miss also waits for the write-back");
        end else
            $display("  stall runs (cycles): clean miss %0d (latency %0d)", runs[0], L);

        if (errors == 0) $display("PASS tb_dcache_wb (%0d loads, %0d misses, %0d write-backs)", loads, misses, wbs);
        else             $display("FAIL tb_dcache_wb errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_dcache_wb timeout"); $finish; end
endmodule
