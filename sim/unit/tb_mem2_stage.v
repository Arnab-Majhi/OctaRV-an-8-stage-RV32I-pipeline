`timescale 1ns/1ps
// tb_mem2_stage: load alignment of mem2_stage on its own.
// lb/lbu at all 4 byte offsets, lh/lhu at both half-word offsets and lw, on
// words whose bytes have the sign bit set and clear; non-loads pass the ALU
// result. The reference picks bytes with a shift and a mask (not the design's
// slicing) and sign-extends by testing the top bit.
module tb_mem2_stage;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_p = 1;

    reg         m1_v = 0, m1_ld = 0;
    reg  [31:0] m1_addr = 0, m1_res = 0, m2_rdata = 0;
    reg  [ 2:0] m1_f3 = 0;
    wire        m2_v, m2_wr, m2_ld, m2_st, m2_ill;
    wire [31:0] m2_pc, m2_instr, m2_res, m2_addr, m2_wdata, m2_val;
    wire [ 3:0] m2_wstrb;
    wire [ 4:0] m2_rd;

    mem2_stage dut (
        .clk(clk), .rst_p(rst_p), .gstall(1'b0),
        .m1_v(m1_v), .m1_pc(32'h0), .m1_instr(32'h0), .m1_res(m1_res), .m1_addr(m1_addr), .m1_wdata(32'h0),
        .m1_wstrb(4'h0), .m1_rd(5'd4), .m1_wr(1'b1), .m1_ld(m1_ld), .m1_st(1'b0), .m1_ill(1'b0), .m1_f3(m1_f3),
        .m2_rdata(m2_rdata),
        .m2_v(m2_v), .m2_pc(m2_pc), .m2_instr(m2_instr), .m2_res(m2_res), .m2_addr(m2_addr), .m2_wdata(m2_wdata),
        .m2_wstrb(m2_wstrb), .m2_rd(m2_rd), .m2_wr(m2_wr), .m2_ld(m2_ld), .m2_st(m2_st), .m2_ill(m2_ill),
        .m2_val(m2_val));

    integer errors = 0, n = 0, w, off, k;
    reg [31:0] words [0:2];
    reg [ 2:0] f3s [0:4];

    function [31:0] ref_load(input [2:0] f3, input [31:0] word, input [1:0] off);
        reg [31:0] b, h;
        begin
            b = (word >> (8 * off)) & 32'hFF;
            h = (word >> (8 * {off[1], 1'b0})) & 32'hFFFF;
            case (f3)
                3'b000: ref_load = b[7]  ? (b | 32'hFFFFFF00) : b;      // lb
                3'b001: ref_load = h[15] ? (h | 32'hFFFF0000) : h;      // lh
                3'b100: ref_load = b;                                   // lbu
                3'b101: ref_load = h;                                   // lhu
                default: ref_load = word;                               // lw
            endcase
        end
    endfunction

    initial begin
        words[0] = 32'h81F28374; words[1] = 32'h7F80FF01; words[2] = 32'h00000000;
        f3s[0] = 3'b000; f3s[1] = 3'b001; f3s[2] = 3'b010; f3s[3] = 3'b100; f3s[4] = 3'b101;
        repeat (2) @(negedge clk);
        rst_p = 0;
        for (w = 0; w < 3; w = w + 1)
            for (k = 0; k < 5; k = k + 1)
                for (off = 0; off < 4; off = off + 1)
                    if (!((f3s[k] == 3'b001 || f3s[k] == 3'b101) && off[0]) && !(f3s[k] == 3'b010 && off != 0)) begin
                        @(negedge clk); m1_v = 1; m1_ld = 1; m1_f3 = f3s[k]; m1_addr = 32'h10000 + off;
                        @(negedge clk); m2_rdata = words[w]; #1;      // the data port answers in MEM2
                        n = n + 1;
                        if (m2_val !== ref_load(f3s[k], words[w], off)) begin
                            errors = errors + 1;
                            $display("ERROR f3=%b word=%h offset=%0d: got %h, expected %h", f3s[k], words[w], off, m2_val, ref_load(f3s[k], words[w], off));
                        end
                    end
        // a non-load passes its ALU result
        @(negedge clk); m1_ld = 0; m1_res = 32'h55AA55AA; m1_addr = 32'h3;
        @(negedge clk); m2_rdata = 32'hFFFFFFFF; #1; n = n + 1;
        if (m2_val !== 32'h55AA55AA) begin errors = errors + 1; $display("ERROR non-load value %h", m2_val); end

        if (errors == 0) $display("PASS tb_mem2_stage (%0d cases)", n);
        else             $display("FAIL tb_mem2_stage errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_mem2_stage timeout"); $finish; end
endmodule
