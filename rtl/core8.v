`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// 8-stage RV32I pipeline: top level (like pipeline.v of the 3-stage).
// Each stage is its own module and owns the pipeline register at its start:
//
//   if1_stage.v  : PC register, branch prediction (BTB lookup), next PC
//   if2_stage.v  : instruction arrives from the I-port (TCM / I-cache / uncached)
//   id_stage.v   : decode, immediate, register-file read, bypass,
//                  load-use hazard, forwarding-select precompute
//   ex1_stage.v  : forwarding mux, ALU, branch compare, address/target
//   ex2_stage.v  : branch resolution (mispredict -> redirect), predictor
//                  update, store byte-enable / data replication
//   mem1_stage.v : data-memory request (D-port: TCM / D-cache / uncached)
//   mem2_stage.v : data-memory response, load align / sign-extend
//   wb_stage.v   : register-file write, commit
//
// This file keeps what belongs to the whole pipeline: the register-file
// init after reset, the global stall / redirect control and the events.
//
// Stall model
//   gstall  (global) : D-port not ready -> every stage holds
//   i_stall (front)  : IF1 instruction not ready -> bubble into IF2
//   lu_hazard        : load-use in ID -> IF1/IF2/ID hold, bubble into EX1
//   redirect         : mispredict in EX2 -> PC := correct target,
//                      IF2/ID/EX1 flushed (4-cycle penalty)
////////////////////////////////////////////////////////////////////////////
module core8 #(
    parameter        BP_EN    = 1,          // 1: BTB + 2-bit predictor, 0: predict not-taken
    parameter        BTB_BITS = 6,          // 2^BTB_BITS BTB entries
    parameter [31:0] RESET_PC = 32'h0000_0000
)(
    input             clk,
    input             rst_n,

    // instruction port
    output     [31:0] if1_pc_o,
    output            if1_adv_o,            // IF1 -> IF2 transfer at this edge
    output            redirect_o,           // effective redirect this cycle
    input             i_stall,              // IF1 instruction not available
    input      [31:0] if2_instr,            // instruction for the IF2 stage

    // data port
    output            m1_valid_o,
    output            m1_load_o,
    output            m1_store_o,
    output     [31:0] m1_addr_o,
    output     [31:0] m1_wdata_o,
    output     [ 3:0] m1_wstrb_o,
    output            m1_adv_o,             // MEM1 -> MEM2 transfer at this edge
    output     [31:0] ex2_addr_o,           // address of the next MEM1 access (early tag lookup)
    input             d_stall,
    input      [31:0] m2_rdata,             // raw word for the load in MEM2

    // status / events (one cycle each)
    output            running,              // register-file init finished
    output            ev_commit,
    output            ev_ctrl,              // branch/jump resolved in EX2
    output            ev_mispredict,
    output            ev_taken,             // EX2 branch/jump actually taken
    output            ev_pred_taken,        // EX2 branch/jump was predicted taken
    output            ev_lu_stall,
    output            ev_i_stall,
    output            ev_d_stall,
    output            exception,            // sticky: illegal instruction committed

    // commit bus (used by the simulation checker)
    output            c_valid,
    output     [31:0] c_pc,
    output     [31:0] c_instr,
    output            c_we,
    output     [ 4:0] c_rd,
    output     [31:0] c_wdata,
    output            c_store,
    output     [31:0] c_addr,
    output     [31:0] c_sdata,
    output     [ 3:0] c_sstrb
);
