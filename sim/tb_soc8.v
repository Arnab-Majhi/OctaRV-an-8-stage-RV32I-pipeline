`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// tb_soc8: runs one program (imem.hex / dmem.hex in the run directory) on
// soc8 and checks it against a built-in RV32I reference model (ISS).
//
// Every committed instruction is compared in lockstep with the ISS:
// PC, instruction, register write (rd, value) and store (addr, data, bytes).
// The program ends when it jumps to address 0 (return from main / start.S).
// Prints one "RESULT ..." line with PASS/FAIL and the performance counters.
////////////////////////////////////////////////////////////////////////////
module tb_soc8;
    parameter BP_EN    = 1;
    parameter MEM_MODE = 0;
    parameter LATENCY  = 25;
    parameter IC_LINES = 64;
    parameter DC_LINES = 64;
    parameter DC_WB    = 1;
    parameter BTB_BITS = 6;
    parameter AW       = 14;
    parameter MAXCYC   = 60000000;

    localparam W = 1 << (AW - 2);

    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg rst_n = 1'b0;

    wire [31:0] cnt_out;
    wire        exception;

    soc8 #(
        .BP_EN(BP_EN), .BTB_BITS(BTB_BITS), .MEM_MODE(MEM_MODE), .LATENCY(LATENCY),
        .IC_LINES(IC_LINES), .DC_LINES(DC_LINES), .DC_WB(DC_WB), .AW(AW),
        .IMEM_HEX("imem.hex"), .DMEM_HEX("dmem.hex")
    ) DUT (
        .clk(clk), .rst_n(rst_n), .cnt_clear(1'b0), .cnt_sel(4'd0), .cnt_out(cnt_out),
        .exception(exception),
        .dbg_pc(), .dbg_running(), .dbg_taken(), .dbg_pred_taken(), .dbg_ctrl(),
        .dbg_mispredict(), .dbg_lu_stall(), .dbg_i_stall(), .dbg_d_stall(),
        .dbg_d_access(), .dbg_d_miss(), .dbg_i_miss(),
        .dbg_st(), .dbg_st_addr(), .dbg_st_data()
    );

    // ---------------------------------------------------------------------
    // reference model (ISS)
    // ---------------------------------------------------------------------
    reg [31:0] IM [0:W-1];
    reg [31:0] DM [0:W-1];
    reg [31:0] X  [0:31];
    reg [31:0] PC;
    integer    icount;

    // results of one ISS step
    reg        s_we;   reg [4:0]  s_rd;   reg [31:0] s_val;
    reg        s_st;   reg [31:0] s_addr; reg [31:0] s_data; reg [3:0] s_strb;
    reg [31:0] s_npc;  reg [31:0] s_instr; reg s_ill;

    `include "iss.vh"

    // ---------------------------------------------------------------------
    // lockstep checking
    // ---------------------------------------------------------------------
    integer i, cyc, end_wait;
    reg     done;
