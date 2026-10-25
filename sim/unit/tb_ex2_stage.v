`timescale 1ns/1ps
// tb_ex2_stage: store formatting and branch-prediction check of ex2_stage.
// Checks: sb/sh/sw data replication and byte enables at every offset; every
// case of the prediction check (report table 6.5) with the right redirect PC;
// the predictor update (allocate, strengthen, weaken, saturate, invalidate).
module tb_ex2_stage;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_p = 1;

    reg         ex1_v = 0, ex1_br = 0, ex1_jmp = 0, ex1_taken = 0, ex1_pt = 0, ex1_ph = 0, ex1_st = 0;
    reg  [31:0] ex1_pc = 32'h300, ex1_pc4 = 32'h304, ex1_addr = 0, ex1_tgt = 0, ex1_sdat = 0, ex1_ptgt = 0;
    reg  [ 2:0] ex1_f3 = 0;
    reg  [ 1:0] ex1_pctr = 0;

    wire        ex2_v, ex2_wr, ex2_ld, ex2_st, ex2_taken, ex2_ill, ex2_pt, ex2_ctrl, mispredict;
    wire [31:0] ex2_pc, ex2_instr, ex2_res, ex2_addr, ex2_sdat, redirect_pc, st_data;
    wire [ 4:0] ex2_rd;
    wire [ 2:0] ex2_f3;
    wire [ 3:0] st_strb;
    wire        bp_upd, bp_upd_inval, bp_upd_uncond;
    wire [31:0] bp_upd_pc, bp_upd_tgt;
    wire [ 1:0] bp_upd_ctr;

    ex2_stage dut (
        .clk(clk), .rst_p(rst_p), .gstall(1'b0), .redirect(1'b0),
        .ex1_v(ex1_v), .ex1_pc(ex1_pc), .ex1_pc4(ex1_pc4), .ex1_instr(32'h13), .ex1_res(32'h0),
        .ex1_addr(ex1_addr), .ex1_tgt(ex1_tgt), .ex1_sdat(ex1_sdat), .ex1_rd(5'd0), .ex1_wr(1'b0),
        .ex1_ld(1'b0), .ex1_st(ex1_st), .ex1_br(ex1_br), .ex1_jmp(ex1_jmp), .ex1_taken(ex1_taken),
        .ex1_ill(1'b0), .ex1_f3(ex1_f3), .ex1_pt(ex1_pt), .ex1_ptgt(ex1_ptgt), .ex1_ph(ex1_ph), .ex1_pctr(ex1_pctr),
        .ex2_v(ex2_v), .ex2_pc(ex2_pc), .ex2_instr(ex2_instr), .ex2_res(ex2_res), .ex2_addr(ex2_addr),
        .ex2_sdat(ex2_sdat), .ex2_rd(ex2_rd), .ex2_wr(ex2_wr), .ex2_ld(ex2_ld), .ex2_st(ex2_st),
        .ex2_taken(ex2_taken), .ex2_ill(ex2_ill), .ex2_f3(ex2_f3), .ex2_pt(ex2_pt),
        .ex2_ctrl(ex2_ctrl), .mispredict(mispredict), .redirect_pc(redirect_pc),
        .bp_upd(bp_upd), .bp_upd_inval(bp_upd_inval), .bp_upd_pc(bp_upd_pc), .bp_upd_tgt(bp_upd_tgt),
        .bp_upd_ctr(bp_upd_ctr), .bp_upd_uncond(bp_upd_uncond), .st_data(st_data), .st_strb(st_strb));

    integer errors = 0, n = 0, off;
    task err(input [8*40-1:0] what);
        begin errors = errors + 1; $display("ERROR %0s: misp=%b redir=%h upd=%b inval=%b ctr=%b tgt=%h unc=%b data=%h strb=%b",
              what, mispredict, redirect_pc, bp_upd, bp_upd_inval, bp_upd_ctr, bp_upd_tgt, bp_upd_uncond, st_data, st_strb); end
    endtask
    task step; begin @(negedge clk); ex1_v = 1; @(negedge clk); n = n + 1; end endtask

    // one control-flow case: kind (0 none, 1 branch, 2 jump), real outcome, prediction
    task cf(input [8*40-1:0] name, input integer kind, input taken, input [31:0] tgt,
            input pt, input [31:0] ptgt, input ph, input [1:0] pctr,
            input e_misp, input [31:0] e_redir, input e_upd, input e_inval, input [1:0] e_ctr, input [31:0] e_tgt);
        begin
            ex1_st = 0; ex1_br = (kind == 1); ex1_jmp = (kind == 2); ex1_taken = taken; ex1_tgt = tgt;
            ex1_pt = pt; ex1_ptgt = ptgt; ex1_ph = ph; ex1_pctr = pctr;
            step;
            if (mispredict !== e_misp || (e_misp && redirect_pc !== e_redir) || bp_upd !== e_upd ||
                (e_upd && (bp_upd_inval !== e_inval || (!e_inval && (bp_upd_ctr !== e_ctr || bp_upd_tgt !== e_tgt ||
                           bp_upd_uncond !== (kind == 2) || bp_upd_pc !== 32'h300)))))
                err(name);
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_p = 0;

        // ---- store formatting --------------------------------------------------------
        for (off = 0; off < 4; off = off + 1) begin
            ex1_st = 1; ex1_f3 = 3'b000; ex1_sdat = 32'h123456AB; ex1_addr = 32'h40 + off; step;
            if (st_data !== 32'hABABABAB || st_strb !== (4'b0001 << off)) err("sb");
        end
        for (off = 0; off < 4; off = off + 2) begin
            ex1_f3 = 3'b001; ex1_sdat = 32'h1234BEEF; ex1_addr = 32'h40 + off; step;
            if (st_data !== 32'hBEEFBEEF || st_strb !== (off ? 4'b1100 : 4'b0011)) err("sh");
        end
        ex1_f3 = 3'b010; ex1_sdat = 32'hCAFE1234; ex1_addr = 32'h40; step;
        if (st_data !== 32'hCAFE1234 || st_strb !== 4'b1111) err("sw");
        ex1_f3 = 3'b000;

        // ---- prediction check + update (report table 6.5 / 6.6) ------------------------------
        //  name                                kind tk tgt     pt ptgt    ph pctr   misp redirect   upd inv ctr    upd tgt
        cf("not taken, predicted not taken",     1,  0, 32'h80, 0, 32'h0,  0, 2'b00, 0, 32'h0,      0,  0,  2'b00, 32'h0);
        cf("not taken, in BTB, weaken",          1,  0, 32'h80, 0, 32'h80, 1, 2'b01, 0, 32'h0,      1,  0,  2'b00, 32'h80);
        cf("taken, first time: allocate 10",     1,  1, 32'h80, 0, 32'h0,  0, 2'b00, 1, 32'h80,     1,  0,  2'b10, 32'h80);
        cf("loop exit: taken predicted, not",    1,  0, 32'h80, 1, 32'h80, 1, 2'b11, 1, 32'h304,    1,  0,  2'b10, 32'h80);
        cf("taken to T, predicted T",            1,  1, 32'h80, 1, 32'h80, 1, 2'b10, 0, 32'h0,      1,  0,  2'b11, 32'h80);
        cf("counter saturates at 11",            1,  1, 32'h80, 1, 32'h80, 1, 2'b11, 0, 32'h0,      1,  0,  2'b11, 32'h80);
        cf("counter saturates at 00",            1,  0, 32'h80, 0, 32'h80, 1, 2'b00, 0, 32'h0,      1,  0,  2'b00, 32'h80);
        cf("taken to other target",              1,  1, 32'hC0, 1, 32'h80, 1, 2'b11, 1, 32'hC0,     1,  0,  2'b11, 32'hC0);
        cf("jump, not in BTB",                   2,  1, 32'h500,0, 32'h0,  0, 2'b00, 1, 32'h500,    1,  0,  2'b11, 32'h500);
        cf("jalr return to a new caller",        2,  1, 32'h600,1, 32'h500,1, 2'b11, 1, 32'h600,    1,  0,  2'b11, 32'h600);
        cf("non-branch predicted taken",         0,  0, 32'h0,  1, 32'h80, 1, 2'b10, 1, 32'h304,    1,  1,  2'b00, 32'h0);
        cf("non-branch, not in BTB",             0,  0, 32'h0,  0, 32'h0,  0, 2'b00, 0, 32'h0,      0,  0,  2'b00, 32'h0);

        if (errors == 0) $display("PASS tb_ex2_stage (%0d cases)", n);
        else             $display("FAIL tb_ex2_stage errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_ex2_stage timeout"); $finish; end
endmodule
