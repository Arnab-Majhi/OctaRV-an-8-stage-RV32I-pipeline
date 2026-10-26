`timescale 1ns/1ps
// tb_bpu: branch target buffer on its own.
// Checks: empty after reset, write then hit, stored counter / target / uncond,
// different tag on the same index misses, two indexes are independent,
// invalidate, reset clears, and the documented partial-tag aliasing.
module tb_bpu;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    reg  [31:0] pc = 0;
    wire        hit, uncond;
    wire [ 1:0] ctr;
    wire [31:0] tgt;
    reg         upd = 0, upd_inval = 0, upd_uncond = 0;
    reg  [31:0] upd_pc = 0, upd_tgt = 0;
    reg  [ 1:0] upd_ctr = 0;

    bpu #(.BITS(6)) dut (
        .clk(clk), .rst_n(rst_n), .pc(pc), .hit(hit), .ctr(ctr), .tgt(tgt), .uncond(uncond),
        .upd(upd), .upd_inval(upd_inval), .upd_pc(upd_pc), .upd_tgt(upd_tgt),
        .upd_ctr(upd_ctr), .upd_uncond(upd_uncond));

    integer errors = 0;

    // one update at the next clock edge
    task write(input [31:0] a, input [31:0] t, input [1:0] c, input u, input inval);
        begin
            @(negedge clk);
            upd = 1; upd_pc = a; upd_tgt = t; upd_ctr = c; upd_uncond = u; upd_inval = inval;
            @(negedge clk);
            upd = 0; upd_inval = 0;
        end
    endtask

    // asynchronous lookup: result is there in the same cycle
    task expect(input [31:0] a, input e_hit, input [1:0] e_ctr, input [31:0] e_tgt, input e_unc, input [8*24-1:0] what);
        begin
            pc = a; #1;
            if (hit !== e_hit || (e_hit && (ctr !== e_ctr || tgt !== e_tgt || uncond !== e_unc))) begin
                errors = errors + 1;
                $display("ERROR %0s: pc=%h hit=%b ctr=%b tgt=%h unc=%b (expected hit=%b ctr=%b tgt=%h unc=%b)",
                         what, a, hit, ctr, tgt, uncond, e_hit, e_ctr, e_tgt, e_unc);
            end
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;

        expect(32'h100, 0, 0, 0, 0, "empty after reset");

        write(32'h100, 32'h200, 2'b10, 0, 0);                   // new branch entry: weakly taken
        expect(32'h100, 1, 2'b10, 32'h200, 0, "hit after write");

        write(32'h100, 32'h200, 2'b11, 0, 0);                   // counter stored as given
        expect(32'h100, 1, 2'b11, 32'h200, 0, "counter 11");
        write(32'h100, 32'h200, 2'b01, 0, 0);
        expect(32'h100, 1, 2'b01, 32'h200, 0, "counter 01");

        expect(32'h200, 0, 0, 0, 0, "same index, other tag");     // idx 0, tag 2

        write(32'h104, 32'h3F0, 2'b11, 1, 0);                   // jump at the next index
        expect(32'h104, 1, 2'b11, 32'h3F0, 1, "uncond entry");
        expect(32'h100, 1, 2'b01, 32'h200, 0, "other index kept");

        write(32'h104, 32'h0, 2'b00, 0, 1);                     // non-branch hit: invalidate
        expect(32'h104, 0, 0, 0, 0, "invalidated");
        expect(32'h100, 1, 2'b01, 32'h200, 0, "invalidate is local");

        // tag = pc[17:8]; bits above 17 are not compared (documented aliasing)
        expect(32'h4_0100, 1, 2'b01, 32'h200, 0, "partial tag alias");

        // all 64 entries can be filled and read back
        begin : fill
            integer i;
            for (i = 0; i < 64; i = i + 1) write(32'h1000 + 4*i, 32'h8000 + 16*i, i[1:0], i[0], 0);
            for (i = 0; i < 64; i = i + 1) expect(32'h1000 + 4*i, 1, i[1:0], 32'h8000 + 16*i, i[0], "64 entries");
        end

        @(negedge clk) rst_n = 0;  @(negedge clk) rst_n = 1;     // reset clears every valid bit
        expect(32'h1000, 0, 0, 0, 0, "reset clears");

        if (errors == 0) $display("PASS tb_bpu");
        else             $display("FAIL tb_bpu errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_bpu timeout"); $finish; end
endmodule
