`timescale 1ns/1ps
// tb_dcache_wt_rand: random stress test of the write-through D-cache (dcache,
// 4-entry write buffer, no-write-allocate) + slow_mem.
// Same random loads/stores as tb_dcache_wb_rand: every load is compared with a
// reference memory (so a load can never see a stale value while stores wait in
// the write buffer), and at the end, after the buffer has drained, main memory
// itself must equal the reference memory word for word (write-through).
module tb_dcache_wt_rand;
    parameter L = 25, LINES = 64, NOPS = 2000, SEED = 2;
    localparam NREG = 5, NWORDS = 32;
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

    dcache #(.AW(14), .LINES(LINES)) dut (
        .clk(clk), .rst_n(rst_n), .valid(cv), .load(cl), .store(cs), .addr(ca), .wdata(cd), .wstrb(cm),
        .adv(adv), .stall(stall), .rdata(rdata),
        .mreq(mreq), .mwe(mwe), .mline(mline), .maddr(maddr), .mwdata(mwdata), .mwstrb(mwstrb),
        .mrvalid(mrvalid), .mrdata(mrdata), .mwack(mwack), .ev_access(ev_access), .ev_miss(ev_miss));
    slow_mem #(.AW(14), .LATENCY(L), .WRITABLE(1)) mem (
        .clk(clk), .rst_n(rst_n), .req(mreq), .we(mwe), .line(mline), .addr(maddr), .wdata(mwdata),
        .wstrb(mwstrb), .wline(128'h0), .busy(), .rvalid(mrvalid), .rdata(mrdata), .wack(mwack));

    reg [1:0]  k_op [0:NOPS-1];  reg [31:0] k_a [0:NOPS-1];  reg [31:0] k_d [0:NOPS-1];  reg [3:0] k_m [0:NOPS-1];
    reg [31:0] ref [0:4095];
    reg [31:0] base [0:NREG-1];
    integer    errors = 0, nxt = 0, loads = 0, stores = 0, misses = 0, st_stall = 0, i, r, seed;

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
        if (nxt < NOPS) begin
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
    always @(posedge clk) begin
        if (ev_miss) misses = misses + 1;
        if (stall && cv && cs) st_stall = st_stall + 1;
    end

    task make_op(input integer n);
        reg [31:0] a, d; integer size;
        begin
            a = base[$unsigned($random(seed)) % NREG] + ($unsigned($random(seed)) % (NWORDS * 4));
            d = $random(seed);
            if ($unsigned($random(seed)) % 2) begin
                k_op[n] = 1; k_a[n] = {a[31:2], 2'b00}; k_d[n] = 0; k_m[n] = 0;
            end else begin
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
        for (i = 0; i < 4096; i = i + 1) begin mem.mem[i] = 32'h5A000000 ^ (i * 32'h01010101); ref[i] = mem.mem[i]; end
        for (i = 0; i < NOPS; i = i + 1) make_op(i);
        repeat (2) @(negedge clk);
        rst_n = 1;
        wait (nxt == NOPS);
        repeat (300) @(negedge clk);
        wait (dut.wb_n == 0);                                   // write buffer drained
        repeat (L + 10) @(negedge clk);

        // write-through: main memory must now hold exactly the reference contents
        for (r = 0; r < NREG; r = r + 1)
            for (i = 0; i < NWORDS; i = i + 1)
                if (mem.mem[(base[r] >> 2) + i] !== ref[(base[r] >> 2) + i]) begin
                    errors = errors + 1;
                    if (errors <= 10) $display("ERROR memory word %h = %h, expected %h", base[r] + 4 * i,
                                               mem.mem[(base[r] >> 2) + i], ref[(base[r] >> 2) + i]);
                end
        if (st_stall == 0) begin errors = errors + 1; $display("ERROR the write buffer never filled: test too weak"); end
        if (errors == 0) $display("PASS tb_dcache_wt_rand (%0d loads checked, %0d stores, %0d misses, %0d store-stall cycles, seed %0d)",
                                  loads, stores, misses, st_stall, SEED);
        else             $display("FAIL tb_dcache_wt_rand errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #50_000_000; $display("FAIL tb_dcache_wt_rand timeout"); $finish; end
endmodule
