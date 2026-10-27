`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// ID : decode, immediate, register-file read, bypass, load-use hazard,
//      forwarding-select precompute, PC + 4 and PC + imm.
//
// Results of older instructions now in EX2, MEM1, MEM2 (non-load) and WB
// are already in pipeline registers, so ID bypasses them here. EX1 then only
// forwards from two places (keeps its critical path short):
//   EX2 : the instruction directly ahead (in EX1 while this one is in ID)
//   WB  : a load that is in MEM2 while this one is in ID (data not ready yet)
// x0 needs no special case: no stage ever has wr = 1 with rd = 0, and the
// register-file init sweep writes 0 to x0.
////////////////////////////////////////////////////////////////////////////
module id_stage (
    input             clk,
    input             rst_p,
    input             gstall,
    input             redirect,
    // from IF2
    input             if2_v,
    input      [31:0] if2_pc,
    input      [31:0] if2_instr,
    input             if2_pt,
    input      [31:0] if2_ptgt,
    input             if2_ph,
    input      [ 1:0] if2_pctr,
    // register-file write port (WB, or the init sweep)
    input             rf_we,
    input      [ 4:0] rf_waddr,
    input      [31:0] rf_wdata,
    // older instructions, for bypass and hazards
    input             ex1_v,  input ex1_wr, input [4:0] ex1_rd, input ex1_ld,
    input             ex2_v,  input ex2_wr, input [4:0] ex2_rd, input ex2_ld, input [31:0] ex2_res,
    input             m1_v,   input m1_wr,  input [4:0] m1_rd,  input m1_ld,  input [31:0] m1_res,
    input             m2_v,   input m2_wr,  input [4:0] m2_rd,  input m2_ld,  input [31:0] m2_res,
    input             wb_v,   input wb_wr,  input [4:0] wb_rd,                input [31:0] wb_val,
    // ID pipeline register
    output reg        id_v,
    output reg [31:0] id_pc,
    output reg [31:0] id_instr,
    output reg        id_pt,
    output reg [31:0] id_ptgt,
    output reg        id_ph,
    output reg [ 1:0] id_pctr,
    // to the EX1 register
    output            lu_hazard,
    output reg [31:0] d_imm,
    output     [31:0] d_pc4,
    output     [31:0] d_pcimm,
    output     [31:0] d_op1,
    output     [31:0] d_op2,
    output     [ 1:0] d_f1,
    output     [ 1:0] d_f2,
    output     [ 4:0] d_rd,
    output            d_wr,                 // writes a register (and is legal)
    output            d_ld,
    output            d_st,
    output            d_br,
    output            d_jal,
    output            d_jalr,
    output            d_sub,
    output            d_sra,
    output     [ 2:0] d_alu_f3,
    output            d_ill
);
`include "rv8_defs.vh"

    always @(posedge clk) begin
        if (rst_p) id_v <= 1'b0;
        else if (!gstall) begin
            if (redirect)        id_v <= 1'b0;             // flush
            else if (lu_hazard)  ;                         // hold
            else begin
                id_v     <= if2_v;
                id_pc    <= if2_pc;
                id_instr <= if2_instr;
                id_pt    <= if2_pt;
                id_ptgt  <= if2_ptgt;
                id_ph    <= if2_ph;
                id_pctr  <= if2_pctr;
            end
        end
    end

    // ---- decode -------------------------------------------------------------
    wire [6:0] d_op  = id_instr[6:0];
    wire [2:0] d_f3  = id_instr[14:12];
    wire [4:0] d_rs1 = id_instr[19:15];
    wire [4:0] d_rs2 = id_instr[24:20];
    assign     d_rd  = id_instr[11:7];

    wire d_lui   = d_op == OP_LUI;
    wire d_auipc = d_op == OP_AUIPC;
    assign d_jal   = d_op == OP_JAL;
    assign d_jalr  = d_op == OP_JALR;
    assign d_br    = d_op == OP_BRANCH;
    assign d_ld    = d_op == OP_LOAD;
    assign d_st    = d_op == OP_STORE;
    wire d_opi   = d_op == OP_OPIMM;
    wire d_opr   = d_op == OP_OP;
    wire d_fence = d_op == OP_FENCE;
    wire d_legal = d_lui | d_auipc | d_jal | d_jalr | d_br | d_ld | d_st | d_opi | d_opr | d_fence;

    wire d_use1  = d_jalr | d_br | d_ld | d_st | d_opi | d_opr;     // reads rs1
    wire d_use2  = d_br | d_st | d_opr;                             // reads rs2
    assign d_wr  = (d_lui | d_auipc | d_jal | d_jalr | d_ld | d_opi | d_opr) && (d_rd != 5'd0) && d_legal;

    always @(*) begin
        case (1'b1)
            d_lui, d_auipc : d_imm = {id_instr[31:12], 12'h000};
            d_jal          : d_imm = {{12{id_instr[31]}}, id_instr[19:12], id_instr[20], id_instr[30:21], 1'b0};
            d_br           : d_imm = {{20{id_instr[31]}}, id_instr[7], id_instr[30:25], id_instr[11:8], 1'b0};
            d_st           : d_imm = {{21{id_instr[31]}}, id_instr[30:25], id_instr[11:7]};
            default        : d_imm = {{21{id_instr[31]}}, id_instr[30:20]};   // I-type
        endcase
    end

    // ALU control for EX1
    assign d_sub    = d_opr && id_instr[30] && (d_f3 == F3_ADD);
    assign d_sra    = (d_opr || d_opi) && id_instr[30] && (d_f3 == F3_SR);
    assign d_alu_f3 = (d_lui || d_auipc) ? F3_ADD : d_f3;
    assign d_ill    = !d_legal;

    // only need the PC and the immediate, so their adders stay out of EX1
    assign d_pc4   = id_pc + 32'd4;
    assign d_pcimm = id_pc + d_imm;

    // ---- register file (LUTRAM, written by WB) ------------------------------
    wire [31:0] rf_r1, rf_r2;
    regfile u_rf (
        .clk   (clk),
        .we    (rf_we),
        .waddr (rf_waddr),
        .wdata (rf_wdata),
        .raddr1(d_rs1),
        .rdata1(rf_r1),
        .raddr2(d_rs2),
        .rdata2(rf_r2)
    );

    // ---- bypass: which older instruction writes rs1 / rs2 ---------------------
    wire h1_ex1 = ex1_v && ex1_wr && (ex1_rd == d_rs1);
    wire h1_ex2 = ex2_v && ex2_wr && (ex2_rd == d_rs1);
    wire h1_m1  = m1_v  && m1_wr  && (m1_rd  == d_rs1);
    wire h1_m2  = m2_v  && m2_wr  && (m2_rd  == d_rs1);
    wire h1_wb  = wb_v  && wb_wr  && (wb_rd  == d_rs1);
    wire h2_ex1 = ex1_v && ex1_wr && (ex1_rd == d_rs2);
    wire h2_ex2 = ex2_v && ex2_wr && (ex2_rd == d_rs2);
    wire h2_m1  = m1_v  && m1_wr  && (m1_rd  == d_rs2);
    wire h2_m2  = m2_v  && m2_wr  && (m2_rd  == d_rs2);
    wire h2_wb  = wb_v  && wb_wr  && (wb_rd  == d_rs2);

    // newest value wins: EX2 > MEM1 > MEM2 > WB > register file
    wire [31:0] d_byp1 = h1_ex2 ? ex2_res : h1_m1 ? m1_res : h1_m2 ? m2_res :
                         h1_wb  ? wb_val  : rf_r1;
    wire [31:0] d_byp2 = h2_ex2 ? ex2_res : h2_m1 ? m1_res : h2_m2 ? m2_res :
                         h2_wb  ? wb_val  : rf_r2;

    // forwarding that must still happen in EX1: {from WB, from EX2}
    assign d_f1 = !d_use1 ? 2'b00 : h1_ex1 ? 2'b01 :
                  (!h1_ex2 && !h1_m1 && h1_m2 && m2_ld) ? 2'b10 : 2'b00;
    assign d_f2 = !d_use2 ? 2'b00 : h2_ex1 ? 2'b01 :
                  (!h2_ex2 && !h2_m1 && h2_m2 && m2_ld) ? 2'b10 : 2'b00;

    // ALU operands: LUI = 0 + imm and AUIPC = pc + imm go through the ALU adder;
    // OP-IMM puts its immediate in the second operand here (no mux in EX1)
    assign d_op1 = d_lui ? 32'h0 : d_auipc ? id_pc : d_byp1;
    assign d_op2 = (d_opi || d_lui || d_auipc) ? d_imm : d_byp2;

    // ---- load-use hazard ------------------------------------------------------
    // load data is forwarded only from WB, so a dependent instruction in ID must
    // wait while the load is in EX1, EX2 or MEM1 (up to 3 bubbles)
    wire dep_ex1 = ex1_v && ex1_ld && ex1_wr &&
                   ((d_use1 && ex1_rd == d_rs1) || (d_use2 && ex1_rd == d_rs2));
    wire dep_ex2 = ex2_v && ex2_ld && ex2_wr &&
                   ((d_use1 && ex2_rd == d_rs1) || (d_use2 && ex2_rd == d_rs2));
    wire dep_m1  = m1_v && m1_ld && m1_wr &&
                   ((d_use1 && m1_rd == d_rs1) || (d_use2 && m1_rd == d_rs2));

    assign lu_hazard = id_v && (dep_ex1 || dep_ex2 || dep_m1);
endmodule
