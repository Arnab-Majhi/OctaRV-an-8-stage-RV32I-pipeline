`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// IF1 : PC register, branch prediction (BTB lookup), next-PC choice.
// The PC goes to the instruction port (core8 output if1_pc_o) in this cycle.
////////////////////////////////////////////////////////////////////////////
module if1_stage #(
    parameter        BP_EN    = 1,          // 1: BTB + 2-bit predictor, 0: predict not-taken
    parameter        BTB_BITS = 6,
    parameter [31:0] RESET_PC = 32'h0000_0000
)(
    input             clk,
    input             rst_n,
    input             rst_p,                // pipeline reset (reset or register-file init)
    input             gstall,
    input             redirect,
    input      [31:0] redirect_pc,
    input             if1_adv,
    // predictor update from EX2
    input             bp_upd,
    input             bp_upd_inval,
    input      [31:0] bp_upd_pc,
    input      [31:0] bp_upd_tgt,
    input      [ 1:0] bp_upd_ctr,
    input             bp_upd_uncond,
    // to IF2
    output reg [31:0] pc_if1,
    output            bp_taken,
    output            bp_hit,
    output     [ 1:0] bp_ctr,
    output     [31:0] bp_tgt
);
    wire bp_uncond;
