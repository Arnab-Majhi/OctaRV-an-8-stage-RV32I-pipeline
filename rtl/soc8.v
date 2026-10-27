`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// soc8: core8 + memory system + performance counters
//
//   MEM_MODE = 0 : on-chip 1-cycle memories (TCM)          -> rows 2, 3
//   MEM_MODE = 1 : L1 I-cache + D-cache in front of slow_mem -> rows 4, 6
//   MEM_MODE = 2 : uncached, every access goes to slow_mem  -> row 5
//
// Instruction and data memories are separate (Harvard), as in the 3-stage.
////////////////////////////////////////////////////////////////////////////
module soc8 #(
    parameter BP_EN    = 1,
    parameter BTB_BITS = 6,
    parameter MEM_MODE = 0,
    parameter LATENCY  = 25,
    parameter IC_LINES = 64,                 // 64 x 16 B = 1 KB
    parameter DC_LINES = 64,
    parameter DC_WB    = 1,                  // D-cache policy: 1 write-back, 0 write-through
    parameter AW       = 14,                 // 16 KB instruction + 16 KB data
    parameter IMEM_HEX = "imem.hex",
    parameter DMEM_HEX = "dmem.hex"
)(
    input             clk,
    input             rst_n,
    input             cnt_clear,
    input      [ 3:0] cnt_sel,
    output     [31:0] cnt_out,
    output            exception,
    // status for the board demo
    output     [31:0] dbg_pc,
    output            dbg_running,
    output            dbg_taken,
    output            dbg_pred_taken,
    output            dbg_ctrl,
    output            dbg_mispredict,
    output            dbg_lu_stall,
    output            dbg_i_stall,
    output            dbg_d_stall,
    output            dbg_d_access,
    output            dbg_d_miss,
    output            dbg_i_miss,
    // data-side store bus (kept visible so synthesis cannot trim the core)
    output            dbg_st,
    output     [31:0] dbg_st_addr,
    output     [31:0] dbg_st_data
);
    // ---------------------------------------------------------------------
    // core
    // ---------------------------------------------------------------------
    wire [31:0] if1_pc, if2_instr;
    wire        if1_adv, redirect, i_stall;
    wire        m1_valid, m1_load, m1_store, m1_adv, d_stall;
    wire [31:0] m1_addr, m1_wdata, m2_rdata;
    wire [31:0] ex2_addr;
    wire [ 3:0] m1_wstrb;
    wire        running;
    wire        ev_commit, ev_ctrl, ev_mispredict, ev_taken, ev_pred_taken;
    wire        ev_lu_stall, ev_i_stall, ev_d_stall;

    core8 #(.BP_EN(BP_EN), .BTB_BITS(BTB_BITS)) u_core (
        .clk          (clk),
        .rst_n        (rst_n),
        .if1_pc_o     (if1_pc),
        .if1_adv_o    (if1_adv),
        .redirect_o   (redirect),
        .i_stall      (i_stall),
        .if2_instr    (if2_instr),
        .m1_valid_o   (m1_valid),
        .m1_load_o    (m1_load),
        .m1_store_o   (m1_store),
        .m1_addr_o    (m1_addr),
        .m1_wdata_o   (m1_wdata),
        .m1_wstrb_o   (m1_wstrb),
        .m1_adv_o     (m1_adv),
        .ex2_addr_o   (ex2_addr),
        .d_stall      (d_stall),
        .m2_rdata     (m2_rdata),
        .running      (running),
        .ev_commit    (ev_commit),
        .ev_ctrl      (ev_ctrl),
        .ev_mispredict(ev_mispredict),
        .ev_taken     (ev_taken),
        .ev_pred_taken(ev_pred_taken),
        .ev_lu_stall  (ev_lu_stall),
        .ev_i_stall   (ev_i_stall),
        .ev_d_stall   (ev_d_stall),
        .exception    (exception),
        .c_valid      (), .c_pc   (), .c_instr(), .c_we   (), .c_rd   (),
        .c_wdata      (), .c_store(), .c_addr (), .c_sdata(), .c_sstrb()
    );

    wire ic_acc, ic_miss, dc_acc, dc_miss, dc_wb;

 // ---------------------------------------------------------------------
    // memory system
    // ---------------------------------------------------------------------
    generate if (MEM_MODE == 0) begin : g_tcm
        iport_tcm #(.AW(AW), .HEX(IMEM_HEX)) u_ip (
            .clk(clk), .rst_n(rst_n), .pc(if1_pc), .adv(if1_adv),
            .stall(i_stall), .instr(if2_instr));
        dport_tcm #(.AW(AW), .HEX(DMEM_HEX)) u_dp (
            .clk(clk), .rst_n(rst_n), .valid(m1_valid), .load(m1_load),
            .store(m1_store), .addr(m1_addr), .wdata(m1_wdata), .wstrb(m1_wstrb),
            .adv(m1_adv), .stall(d_stall), .rdata(m2_rdata));
        assign ic_acc = if1_adv;  assign ic_miss = 1'b0;
        assign dc_acc = m1_valid && (m1_load || m1_store) && m1_adv;
        assign dc_miss = 1'b0;  assign dc_wb = 1'b0;
// ---------------------------------------------------------------------
    // debug / demo status
    // ---------------------------------------------------------------------
    assign dbg_pc         = if1_pc;
    assign dbg_running    = running;
    assign dbg_taken      = ev_taken;
    assign dbg_pred_taken = ev_pred_taken;
    assign dbg_ctrl       = ev_ctrl;
    assign dbg_mispredict = ev_mispredict;
    assign dbg_lu_stall   = ev_lu_stall;
    assign dbg_i_stall    = ev_i_stall;
    assign dbg_d_stall    = ev_d_stall;
    assign dbg_d_access   = dc_acc;
    assign dbg_d_miss     = dc_miss;
    assign dbg_i_miss     = ic_miss;
    assign dbg_st         = m1_valid && m1_store && m1_adv;
    assign dbg_st_addr    = m1_addr;
    assign dbg_st_data    = m1_wdata;
endmodule