`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// IF2 : the instruction arrives from the instruction port.
// This stage is only its pipeline register: the PC and the prediction made
// in IF1. The instruction word itself comes from the port (if2_instr in
// core8), whose block RAM output register plays the role of this register.
////////////////////////////////////////////////////////////////////////////
module if2_stage (
    input             clk,
    input             rst_p,
    input             gstall,
    input             redirect,
    input             lu_hazard,
    input             i_stall,
    // from IF1
    input      [31:0] pc_if1,
    input             bp_taken,
    input      [31:0] bp_tgt,
    input             bp_hit,
    input      [ 1:0] bp_ctr,
    // IF2 pipeline register
    output reg        if2_v,
    output reg [31:0] if2_pc,
    output reg        if2_pt,               // predicted taken
    output reg [31:0] if2_ptgt,             // predicted target
    output reg        if2_ph,               // BTB hit
    output reg [ 1:0] if2_pctr              // counter at prediction time
);
    always @(posedge clk) begin
        if (rst_p) if2_v <= 1'b0;
        else if (!gstall) begin
            if (redirect)        if2_v <= 1'b0;            // flush
            else if (lu_hazard)  ;                         // hold
            else if (i_stall)    if2_v <= 1'b0;            // I-cache miss: bubble
            else begin
                if2_v    <= 1'b1;
                if2_pc   <= pc_if1;
                if2_pt   <= bp_taken;
                if2_ptgt <= bp_tgt;
                if2_ph   <= bp_hit;
                if2_pctr <= bp_ctr;
            end
        end
    end
endmodule
