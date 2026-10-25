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

// =========================================================================
// Register-file init after reset (LUTRAM has no reset: write x0..x31 = 0)
// =========================================================================
reg  [5:0] init_cnt;
wire       init_busy = !init_cnt[5];
always @(posedge clk) begin
    if (!rst_n)          init_cnt <= 6'd0;
    else if (init_busy)  init_cnt <= init_cnt + 6'd1;
end
assign running = !init_busy;

wire rst_p = !rst_n || init_busy;           // pipeline held in reset during init
// =========================================================================
// Wires between the stages (named like the pipeline registers they carry)
// =========================================================================
// IF1
wire [31:0] pc_if1, bp_tgt;
wire        bp_taken, bp_hit;
wire [ 1:0] bp_ctr;
// IF2
wire        if2_v, if2_pt, if2_ph;
wire [31:0] if2_pc, if2_ptgt;
wire [ 1:0] if2_pctr;
// ID
wire        id_v, id_pt, id_ph;
wire [31:0] id_pc, id_instr, id_ptgt;
wire [ 1:0] id_pctr;
wire [31:0] d_imm, d_pc4, d_pcimm, d_op1, d_op2;
wire [ 1:0] d_f1, d_f2;
wire [ 4:0] d_rd;
wire        d_wr, d_ld, d_st, d_br, d_jal, d_jalr, d_sub, d_sra, d_ill;
wire [ 2:0] d_alu_f3;
// EX1
wire        ex1_v, ex1_wr, ex1_ld, ex1_st, ex1_br, ex1_ill, ex1_pt, ex1_ph;
wire [31:0] ex1_pc, ex1_pc4, ex1_instr, ex1_ptgt;
wire [ 1:0] ex1_f1, ex1_f2, ex1_pctr;
wire [ 4:0] ex1_rd;
wire [ 2:0] ex1_f3;
wire [31:0] ex1_res, ex1_addr, ex1_tgt, ex1_sdat;
wire        ex1_taken, ex1_jmp;
// EX2
wire        ex2_v, ex2_wr, ex2_ld, ex2_st, ex2_taken, ex2_ill, ex2_pt, ex2_ctrl;
wire [31:0] ex2_pc, ex2_instr, ex2_res, ex2_addr, ex2_sdat;
wire [ 4:0] ex2_rd;
wire [ 2:0] ex2_f3;
wire [31:0] redirect_pc, st_data;
wire [ 3:0] st_strb;
wire        bp_upd, bp_upd_inval, bp_upd_uncond;
wire [31:0] bp_upd_pc, bp_upd_tgt;
wire [ 1:0] bp_upd_ctr;
// MEM1
wire        m1_v, m1_wr, m1_ld, m1_st, m1_ill;
wire [31:0] m1_pc, m1_instr, m1_res, m1_addr, m1_wdata;
wire [ 3:0] m1_wstrb;
wire [ 4:0] m1_rd;
wire [ 2:0] m1_f3;
// MEM2
wire        m2_v, m2_wr, m2_ld, m2_st, m2_ill;
wire [31:0] m2_pc, m2_instr, m2_res, m2_addr, m2_wdata, m2_val;
wire [ 3:0] m2_wstrb;
wire [ 4:0] m2_rd;
// WB
wire        wb_v, wb_wr, commit;
wire [31:0] wb_pc, wb_val;
wire [ 4:0] wb_rd;

// =========================================================================
// Global control
// =========================================================================
wire gstall = d_stall;
wire lu_hazard;
wire mispredict;
wire redirect = mispredict && !gstall;
wire if1_adv  = !gstall && !redirect && !i_stall && !lu_hazard;

assign if1_pc_o   = pc_if1;
assign if1_adv_o  = if1_adv && !rst_p;
assign redirect_o = redirect && !rst_p;
assign ex2_addr_o = ex2_addr;
// register-file write port: WB, or the init sweep
wire        rf_we    = (wb_v && wb_wr && !gstall) || init_busy;
wire [ 4:0] rf_waddr = init_busy ? init_cnt[4:0] : wb_rd;
wire [31:0] rf_wdata = init_busy ? 32'h0 : wb_val;

// =========================================================================
// The eight stages
// =========================================================================
if1_stage #(.BP_EN(BP_EN), .BTB_BITS(BTB_BITS), .RESET_PC(RESET_PC)) u_if1 (
    .clk(clk), .rst_n(rst_n), .rst_p(rst_p), .gstall(gstall),
    .redirect(redirect), .redirect_pc(redirect_pc), .if1_adv(if1_adv),
    .bp_upd(bp_upd), .bp_upd_inval(bp_upd_inval), .bp_upd_pc(bp_upd_pc),
    .bp_upd_tgt(bp_upd_tgt), .bp_upd_ctr(bp_upd_ctr), .bp_upd_uncond(bp_upd_uncond),
    .pc_if1(pc_if1), .bp_taken(bp_taken), .bp_hit(bp_hit), .bp_ctr(bp_ctr), .bp_tgt(bp_tgt));

if2_stage u_if2 (
    .clk(clk), .rst_p(rst_p), .gstall(gstall), .redirect(redirect),
    .lu_hazard(lu_hazard), .i_stall(i_stall),
    .pc_if1(pc_if1), .bp_taken(bp_taken), .bp_tgt(bp_tgt), .bp_hit(bp_hit), .bp_ctr(bp_ctr),
    .if2_v(if2_v), .if2_pc(if2_pc), .if2_pt(if2_pt), .if2_ptgt(if2_ptgt),
    .if2_ph(if2_ph), .if2_pctr(if2_pctr));

id_stage u_id (
    .clk(clk), .rst_p(rst_p), .gstall(gstall), .redirect(redirect),
    .if2_v(if2_v), .if2_pc(if2_pc), .if2_instr(if2_instr), .if2_pt(if2_pt),
    .if2_ptgt(if2_ptgt), .if2_ph(if2_ph), .if2_pctr(if2_pctr),
    .rf_we(rf_we), .rf_waddr(rf_waddr), .rf_wdata(rf_wdata),
    .ex1_v(ex1_v), .ex1_wr(ex1_wr), .ex1_rd(ex1_rd), .ex1_ld(ex1_ld),
    .ex2_v(ex2_v), .ex2_wr(ex2_wr), .ex2_rd(ex2_rd), .ex2_ld(ex2_ld), .ex2_res(ex2_res),
    .m1_v(m1_v),   .m1_wr(m1_wr),   .m1_rd(m1_rd),   .m1_ld(m1_ld),   .m1_res(m1_res),
    .m2_v(m2_v),   .m2_wr(m2_wr),   .m2_rd(m2_rd),   .m2_ld(m2_ld),   .m2_res(m2_res),
    .wb_v(wb_v),   .wb_wr(wb_wr),   .wb_rd(wb_rd),                    .wb_val(wb_val),
    .id_v(id_v), .id_pc(id_pc), .id_instr(id_instr), .id_pt(id_pt), .id_ptgt(id_ptgt),
    .id_ph(id_ph), .id_pctr(id_pctr),
    .lu_hazard(lu_hazard), .d_imm(d_imm), .d_pc4(d_pc4), .d_pcimm(d_pcimm),
    .d_op1(d_op1), .d_op2(d_op2), .d_f1(d_f1), .d_f2(d_f2), .d_rd(d_rd), .d_wr(d_wr),
    .d_ld(d_ld), .d_st(d_st), .d_br(d_br), .d_jal(d_jal), .d_jalr(d_jalr),
    .d_sub(d_sub), .d_sra(d_sra), .d_alu_f3(d_alu_f3), .d_ill(d_ill));

ex1_stage u_ex1 (
    .clk(clk), .rst_p(rst_p), .gstall(gstall), .redirect(redirect), .lu_hazard(lu_hazard),
    .id_v(id_v), .id_pc(id_pc), .id_instr(id_instr), .id_pt(id_pt), .id_ptgt(id_ptgt),
    .id_ph(id_ph), .id_pctr(id_pctr),
    .d_imm(d_imm), .d_pc4(d_pc4), .d_pcimm(d_pcimm), .d_op1(d_op1), .d_op2(d_op2),
    .d_f1(d_f1), .d_f2(d_f2), .d_rd(d_rd), .d_wr(d_wr), .d_ld(d_ld), .d_st(d_st),
    .d_br(d_br), .d_jal(d_jal), .d_jalr(d_jalr), .d_sub(d_sub), .d_sra(d_sra),
    .d_alu_f3(d_alu_f3), .d_ill(d_ill),
    .ex2_res(ex2_res), .wb_val(wb_val),
    .ex1_v(ex1_v), .ex1_pc(ex1_pc), .ex1_pc4(ex1_pc4), .ex1_instr(ex1_instr),
    .ex1_f1(ex1_f1), .ex1_f2(ex1_f2), .ex1_rd(ex1_rd), .ex1_wr(ex1_wr), .ex1_ld(ex1_ld),
    .ex1_st(ex1_st), .ex1_br(ex1_br), .ex1_f3(ex1_f3), .ex1_ill(ex1_ill),
    .ex1_pt(ex1_pt), .ex1_ptgt(ex1_ptgt), .ex1_ph(ex1_ph), .ex1_pctr(ex1_pctr),
    .ex1_res(ex1_res), .ex1_addr(ex1_addr), .ex1_tgt(ex1_tgt), .ex1_taken(ex1_taken),
    .ex1_jmp(ex1_jmp), .ex1_sdat(ex1_sdat));

ex2_stage u_ex2 (
    .clk(clk), .rst_p(rst_p), .gstall(gstall), .redirect(redirect),
    .ex1_v(ex1_v), .ex1_pc(ex1_pc), .ex1_pc4(ex1_pc4), .ex1_instr(ex1_instr),
    .ex1_res(ex1_res), .ex1_addr(ex1_addr), .ex1_tgt(ex1_tgt), .ex1_sdat(ex1_sdat),
    .ex1_rd(ex1_rd), .ex1_wr(ex1_wr), .ex1_ld(ex1_ld), .ex1_st(ex1_st), .ex1_br(ex1_br),
    .ex1_jmp(ex1_jmp), .ex1_taken(ex1_taken), .ex1_ill(ex1_ill), .ex1_f3(ex1_f3),
    .ex1_pt(ex1_pt), .ex1_ptgt(ex1_ptgt), .ex1_ph(ex1_ph), .ex1_pctr(ex1_pctr),
    .ex2_v(ex2_v), .ex2_pc(ex2_pc), .ex2_instr(ex2_instr), .ex2_res(ex2_res),
    .ex2_addr(ex2_addr), .ex2_sdat(ex2_sdat), .ex2_rd(ex2_rd), .ex2_wr(ex2_wr),
    .ex2_ld(ex2_ld), .ex2_st(ex2_st), .ex2_taken(ex2_taken), .ex2_ill(ex2_ill),
    .ex2_f3(ex2_f3), .ex2_pt(ex2_pt),
    .ex2_ctrl(ex2_ctrl), .mispredict(mispredict), .redirect_pc(redirect_pc),
    .bp_upd(bp_upd), .bp_upd_inval(bp_upd_inval), .bp_upd_pc(bp_upd_pc),
    .bp_upd_tgt(bp_upd_tgt), .bp_upd_ctr(bp_upd_ctr), .bp_upd_uncond(bp_upd_uncond),
    .st_data(st_data), .st_strb(st_strb));

mem1_stage u_mem1 (
    .clk(clk), .rst_p(rst_p), .gstall(gstall),
    .ex2_v(ex2_v), .ex2_pc(ex2_pc), .ex2_instr(ex2_instr), .ex2_res(ex2_res),
    .ex2_addr(ex2_addr), .ex2_sdat(ex2_sdat), .st_data(st_data), .st_strb(st_strb),
    .ex2_rd(ex2_rd), .ex2_wr(ex2_wr), .ex2_ld(ex2_ld), .ex2_st(ex2_st),
    .ex2_ill(ex2_ill), .ex2_f3(ex2_f3),
    .m1_v(m1_v), .m1_pc(m1_pc), .m1_instr(m1_instr), .m1_res(m1_res), .m1_addr(m1_addr),
    .m1_wdata(m1_wdata), .m1_wstrb(m1_wstrb), .m1_rd(m1_rd), .m1_wr(m1_wr),
    .m1_ld(m1_ld), .m1_st(m1_st), .m1_ill(m1_ill), .m1_f3(m1_f3),
    .m1_valid_o(m1_valid_o), .m1_load_o(m1_load_o), .m1_store_o(m1_store_o),
    .m1_addr_o(m1_addr_o), .m1_wdata_o(m1_wdata_o), .m1_wstrb_o(m1_wstrb_o),
    .m1_adv_o(m1_adv_o));

mem2_stage u_mem2 (
    .clk(clk), .rst_p(rst_p), .gstall(gstall),
    .m1_v(m1_v), .m1_pc(m1_pc), .m1_instr(m1_instr), .m1_res(m1_res), .m1_addr(m1_addr),
    .m1_wdata(m1_wdata), .m1_wstrb(m1_wstrb), .m1_rd(m1_rd), .m1_wr(m1_wr),
    .m1_ld(m1_ld), .m1_st(m1_st), .m1_ill(m1_ill), .m1_f3(m1_f3),
    .m2_rdata(m2_rdata),
    .m2_v(m2_v), .m2_pc(m2_pc), .m2_instr(m2_instr), .m2_res(m2_res), .m2_addr(m2_addr),
    .m2_wdata(m2_wdata), .m2_wstrb(m2_wstrb), .m2_rd(m2_rd), .m2_wr(m2_wr),
    .m2_ld(m2_ld), .m2_st(m2_st), .m2_ill(m2_ill), .m2_val(m2_val));

wb_stage u_wb (
    .clk(clk), .rst_n(rst_n), .rst_p(rst_p), .gstall(gstall),
    .m2_v(m2_v), .m2_pc(m2_pc), .m2_instr(m2_instr), .m2_val(m2_val), .m2_addr(m2_addr),
    .m2_wdata(m2_wdata), .m2_wstrb(m2_wstrb), .m2_rd(m2_rd), .m2_wr(m2_wr),
    .m2_st(m2_st), .m2_ill(m2_ill),
    .wb_v(wb_v), .wb_pc(wb_pc), .wb_val(wb_val), .wb_rd(wb_rd), .wb_wr(wb_wr),
    .commit(commit), .exception(exception),
    .c_instr(c_instr), .c_store(c_store), .c_addr(c_addr), .c_sdata(c_sdata), .c_sstrb(c_sstrb));

// =========================================================================
// Commit bus and events
// =========================================================================
assign c_valid = commit;
assign c_pc    = wb_pc;
assign c_we    = wb_wr;
assign c_rd    = wb_rd;
assign c_wdata = wb_val;

assign ev_commit     = commit;
assign ev_ctrl       = ex2_v && ex2_ctrl && !gstall && !rst_p;
assign ev_mispredict = redirect && !rst_p;
assign ev_taken      = ex2_v && ex2_ctrl && ex2_taken;
assign ev_pred_taken = ex2_v && ex2_pt;
assign ev_lu_stall   = lu_hazard && !gstall && !redirect && !rst_p;
assign ev_i_stall    = i_stall && !lu_hazard && !gstall && !redirect && !rst_p;
assign ev_d_stall    = gstall && !rst_p;

endmodule
