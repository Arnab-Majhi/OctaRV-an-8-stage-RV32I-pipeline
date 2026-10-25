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

    generate if (BP_EN != 0) begin : g_bp
        bpu #(.BITS(BTB_BITS)) u_bpu (
            .clk        (clk),
            .rst_n      (rst_n),
            .pc         (pc_if1),
            .hit        (bp_hit),
            .ctr        (bp_ctr),
            .tgt        (bp_tgt),
            .uncond     (bp_uncond),
            .upd        (bp_upd),
            .upd_inval  (bp_upd_inval),
            .upd_pc     (bp_upd_pc),
            .upd_tgt    (bp_upd_tgt),
            .upd_ctr    (bp_upd_ctr),
            .upd_uncond (bp_upd_uncond)
        );
    end else begin : g_nobp
        assign bp_hit = 1'b0;  assign bp_ctr = 2'b00;
        assign bp_tgt = 32'h0; assign bp_uncond = 1'b0;
    end endgenerate

    assign bp_taken = (BP_EN != 0) && bp_hit && (bp_uncond || bp_ctr[1]);
    wire [31:0] pc_pred = bp_taken ? bp_tgt : pc_if1 + 32'd4;

    always @(posedge clk) begin
        if (rst_p)            pc_if1 <= RESET_PC;
        else if (!gstall) begin
            if (redirect)     pc_if1 <= redirect_pc;    // mispredict: go to the right place
            else if (if1_adv) pc_if1 <= pc_pred;        // follow the prediction
        end                                             // otherwise hold
    end
endmodule
