`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// EX2 : branch resolution (check the IF1 prediction -> redirect), predictor
//       update, store data replication and byte enables.
// Every input of the check is a pipeline register, so the check is short.
////////////////////////////////////////////////////////////////////////////
module ex2_stage (
    input             clk,
    input             rst_p,
    input             gstall,
    input             redirect,
    // from EX1
    input             ex1_v,
    input      [31:0] ex1_pc, ex1_pc4, ex1_instr, ex1_res, ex1_addr, ex1_tgt, ex1_sdat,
    input      [ 4:0] ex1_rd,
    input             ex1_wr, ex1_ld, ex1_st, ex1_br, ex1_jmp, ex1_taken, ex1_ill,
    input      [ 2:0] ex1_f3,
    input             ex1_pt,
    input      [31:0] ex1_ptgt,
    input             ex1_ph,
    input      [ 1:0] ex1_pctr,
    // EX2 pipeline register (fields read by other stages)
    output reg        ex2_v,
    output reg [31:0] ex2_pc,
    output reg [31:0] ex2_instr,
    output reg [31:0] ex2_res,
    output reg [31:0] ex2_addr,
    output reg [31:0] ex2_sdat,
    output reg [ 4:0] ex2_rd,
    output reg        ex2_wr,
    output reg        ex2_ld,
    output reg        ex2_st,
    output reg        ex2_taken,
    output reg        ex2_ill,
    output reg [ 2:0] ex2_f3,
    output reg        ex2_pt,
    // branch resolution
    output            ex2_ctrl,             // a branch or a jump
    output            mispredict,
    output     [31:0] redirect_pc,
    // predictor update
    output            bp_upd,
    output            bp_upd_inval,
    output     [31:0] bp_upd_pc,
    output     [31:0] bp_upd_tgt,
    output     [ 1:0] bp_upd_ctr,
    output            bp_upd_uncond,
    // store formatting for the MEM1 register
    output reg [31:0] st_data,
    output reg [ 3:0] st_strb
);
`include "rv8_defs.vh"

    reg [31:0] ex2_pc4, ex2_tgt, ex2_ptgt;
    reg        ex2_br, ex2_jmp, ex2_ph;
    reg [ 1:0] ex2_pctr;

    always @(posedge clk) begin
        if (rst_p) ex2_v <= 1'b0;
        else if (!gstall) begin
            ex2_v     <= ex1_v && !redirect;
            ex2_pc    <= ex1_pc;
            ex2_pc4   <= ex1_pc4;
            ex2_instr <= ex1_instr;
            ex2_res   <= ex1_res;
            ex2_addr  <= ex1_addr;
            ex2_tgt   <= ex1_tgt;
            ex2_sdat  <= ex1_sdat;
            ex2_rd    <= ex1_rd;
            ex2_wr    <= ex1_wr;
            ex2_ld    <= ex1_ld;
            ex2_st    <= ex1_st;
            ex2_br    <= ex1_br;
            ex2_jmp   <= ex1_jmp;
            ex2_taken <= ex1_taken;
            ex2_f3    <= ex1_f3;
            ex2_ill   <= ex1_ill;
            ex2_pt    <= ex1_pt;
            ex2_ptgt  <= ex1_ptgt;
            ex2_ph    <= ex1_ph;
            ex2_pctr  <= ex1_pctr;
        end
    end

    // ---- check the prediction made in IF1 ---------------------------------------
    assign ex2_ctrl    = ex2_br || ex2_jmp;
    assign mispredict  = ex2_v && (ex2_ctrl ? ((ex2_taken != ex2_pt) ||
                                               (ex2_taken && ex2_tgt != ex2_ptgt))
                                            : ex2_pt);
    assign redirect_pc = ex2_taken ? ex2_tgt : ex2_pc4;

    // ---- predictor update: allocate/strengthen on taken, weaken on not-taken,
    //      invalidate an entry that predicted a non-branch as taken -------------
    wire [1:0] ctr_inc = (ex2_pctr == 2'b11) ? 2'b11 : ex2_pctr + 2'b01;
    wire [1:0] ctr_dec = (ex2_pctr == 2'b00) ? 2'b00 : ex2_pctr - 2'b01;

    assign bp_upd        = ex2_v && !gstall && !rst_p &&
                           ((ex2_ctrl && (ex2_taken || ex2_ph)) || (!ex2_ctrl && ex2_ph));
    assign bp_upd_inval  = !ex2_ctrl;
    assign bp_upd_pc     = ex2_pc;
    assign bp_upd_tgt    = ex2_taken ? ex2_tgt : ex2_ptgt;
    assign bp_upd_uncond = ex2_jmp;
    assign bp_upd_ctr    = ex2_jmp   ? 2'b11 :
                           ex2_taken ? (ex2_ph ? ctr_inc : 2'b10) : ctr_dec;

    // ---- store data / byte enables ------------------------------------------------
    always @(*) begin
        case (ex2_f3)
            F3_SB  : begin st_data = {4{ex2_sdat[7:0]}};  st_strb = 4'b0001 << ex2_addr[1:0]; end
            F3_SH  : begin st_data = {2{ex2_sdat[15:0]}}; st_strb = ex2_addr[1] ? 4'b1100 : 4'b0011; end
            default: begin st_data = ex2_sdat;            st_strb = 4'b1111; end
        endcase
    end
endmodule
