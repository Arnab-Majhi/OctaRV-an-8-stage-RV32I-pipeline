`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// EX1 : forwarding mux, ALU, branch compare, address and jump target.
// One LUT level of forwarding: ID already bypassed everything except the
// instruction directly ahead (now in EX2) and a load now in WB.
////////////////////////////////////////////////////////////////////////////
module ex1_stage (
    input             clk,
    input             rst_p,
    input             gstall,
    input             redirect,
    input             lu_hazard,
    // from ID
    input             id_v,
    input      [31:0] id_pc,
    input      [31:0] id_instr,
    input             id_pt,
    input      [31:0] id_ptgt,
    input             id_ph,
    input      [ 1:0] id_pctr,
    input      [31:0] d_imm, d_pc4, d_pcimm, d_op1, d_op2,
    input      [ 1:0] d_f1, d_f2,
    input      [ 4:0] d_rd,
    input             d_wr, d_ld, d_st, d_br, d_jal, d_jalr, d_sub, d_sra,
    input      [ 2:0] d_alu_f3,
    input             d_ill,
    // forwarding sources
    input      [31:0] ex2_res,
    input      [31:0] wb_val,
    // EX1 pipeline register (fields read by other stages)
    output reg        ex1_v,
    output reg [31:0] ex1_pc,
    output reg [31:0] ex1_pc4,
    output reg [31:0] ex1_instr,
    output reg [ 1:0] ex1_f1,
    output reg [ 1:0] ex1_f2,
    output reg [ 4:0] ex1_rd,
    output reg        ex1_wr,
    output reg        ex1_ld,
    output reg        ex1_st,
    output reg        ex1_br,
    output reg [ 2:0] ex1_f3,
    output reg        ex1_ill,
    output reg        ex1_pt,
    output reg [31:0] ex1_ptgt,
    output reg        ex1_ph,
    output reg [ 1:0] ex1_pctr,
    // results for the EX2 register
    output     [31:0] ex1_res,
    output     [31:0] ex1_addr,
    output     [31:0] ex1_tgt,
    output            ex1_taken,
    output            ex1_jmp,
    output     [31:0] ex1_sdat              // store data (forwarded rs2)
);
`include "rv8_defs.vh"

    reg [31:0] ex1_imm, ex1_pcimm, ex1_rs1v, ex1_rs2v;
    reg        ex1_jal, ex1_jalr, ex1_sub, ex1_sra;

    always @(posedge clk) begin
        if (rst_p) ex1_v <= 1'b0;
        else if (!gstall) begin
            if (redirect || lu_hazard) ex1_v <= 1'b0;      // flush / bubble
            else begin
                ex1_v      <= id_v;
                ex1_pc     <= id_pc;
                ex1_instr  <= id_instr;
                ex1_imm    <= d_imm;
                ex1_pc4    <= d_pc4;
                ex1_pcimm  <= d_pcimm;
                ex1_rs1v   <= d_op1;
                ex1_rs2v   <= d_op2;
                ex1_f1     <= d_f1;
                ex1_f2     <= d_f2;
                ex1_rd     <= d_rd;
                ex1_wr     <= d_wr;
                ex1_ld     <= d_ld;
                ex1_st     <= d_st;
                ex1_br     <= d_br;
                ex1_jal    <= d_jal;
                ex1_jalr   <= d_jalr;
                ex1_sub    <= d_sub;
                ex1_sra    <= d_sra;
                ex1_f3     <= d_alu_f3;
                ex1_ill    <= d_ill;
                ex1_pt     <= id_pt;
                ex1_ptgt   <= id_ptgt;
                ex1_ph     <= id_ph;
                ex1_pctr   <= id_pctr;
            end
        end
    end

    // ---- forwarding: {from WB, from EX2} ---------------------------------------
    wire [31:0] a = ex1_f1[0] ? ex2_res : ex1_f1[1] ? wb_val : ex1_rs1v;
    wire [31:0] b = ex1_f2[0] ? ex2_res : ex1_f2[1] ? wb_val : ex1_rs2v;

    // ---- ALU (immediate already selected into b in ID) -----------------------
    wire [31:0] addsub  = ex1_sub ? (a - b) : (a + b);
    wire        lt_s    = $signed(a) < $signed(b);
    wire        lt_u    = a < b;
    wire [ 4:0] shamt   = b[4:0];
    // computed on its own: inside a ?: with an unsigned operand, >>> becomes logical
    wire [31:0] sra_res = $signed(a) >>> shamt;

    reg [31:0] alu_res;
    always @(*) begin
        case (ex1_f3)
            F3_ADD : alu_res = addsub;
            F3_SLL : alu_res = a << shamt;
            F3_SLT : alu_res = {31'b0, lt_s};
            F3_SLTU: alu_res = {31'b0, lt_u};
            F3_XOR : alu_res = a ^ b;
            F3_SR  : alu_res = ex1_sra ? sra_res : (a >> shamt);
            F3_OR  : alu_res = a | b;
            default: alu_res = a & b;
        endcase
    end

    // ---- branch condition (rs1 vs rs2) -------------------------------------------
    wire br_eq  = (a == b);
    wire br_lt  = $signed(a) < $signed(b);
    wire br_ltu = a < b;
    reg  br_cond;
    always @(*) begin
        case (ex1_f3)
            F3_BEQ : br_cond =  br_eq;
            F3_BNE : br_cond = !br_eq;
            F3_BLT : br_cond =  br_lt;
            F3_BGE : br_cond = !br_lt;
            F3_BLTU: br_cond =  br_ltu;
            F3_BGEU: br_cond = !br_ltu;
            default: br_cond = 1'b0;
        endcase
    end

    // ---- address, target, result ---------------------------------------------------
    assign ex1_addr  = a + ex1_imm;                       // load/store address, JALR target
    assign ex1_taken = ex1_jal || ex1_jalr || (ex1_br && br_cond);
    assign ex1_tgt   = ex1_jalr ? {ex1_addr[31:1], 1'b0} : ex1_pcimm;
    assign ex1_jmp   = ex1_jal || ex1_jalr;
    assign ex1_res   = ex1_jmp ? ex1_pc4 : alu_res;      // jumps write PC + 4
    assign ex1_sdat  = b;
endmodule
