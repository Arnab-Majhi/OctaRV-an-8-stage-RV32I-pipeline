`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// MEM2 : data-memory response. The port returns the whole 32-bit word; MEM2
// picks the byte or half-word with this load's own address (m2_addr) and
// sign- or zero-extends it. m2_val is the value WB will write.
////////////////////////////////////////////////////////////////////////////
module mem2_stage (
    input             clk,
    input             rst_p,
    input             gstall,
    // from MEM1
    input             m1_v,
    input      [31:0] m1_pc, m1_instr, m1_res, m1_addr, m1_wdata,
    input      [ 3:0] m1_wstrb,
    input      [ 4:0] m1_rd,
    input             m1_wr, m1_ld, m1_st, m1_ill,
    input      [ 2:0] m1_f3,
    // data port
    input      [31:0] m2_rdata,             // raw word for the load in MEM2
    // MEM2 pipeline register
    output reg        m2_v,
    output reg [31:0] m2_pc,
    output reg [31:0] m2_instr,
    output reg [31:0] m2_res,
    output reg [31:0] m2_addr,
    output reg [31:0] m2_wdata,
    output reg [ 3:0] m2_wstrb,
    output reg [ 4:0] m2_rd,
    output reg        m2_wr,
    output reg        m2_ld,
    output reg        m2_st,
    output reg        m2_ill,
    // to WB
    output     [31:0] m2_val                // load value or ALU result
);
`include "rv8_defs.vh"

    reg [2:0] m2_f3;

    always @(posedge clk) begin
        if (rst_p) m2_v <= 1'b0;
        else if (!gstall) begin
            m2_v     <= m1_v;
            m2_pc    <= m1_pc;
            m2_instr <= m1_instr;
            m2_res   <= m1_res;
            m2_addr  <= m1_addr;
            m2_wdata <= m1_wdata;
            m2_wstrb <= m1_wstrb;
            m2_rd    <= m1_rd;
            m2_wr    <= m1_wr;
            m2_ld    <= m1_ld;
            m2_st    <= m1_st;
            m2_f3    <= m1_f3;
            m2_ill   <= m1_ill;
        end
    end

    // ---- load align / sign-extend ---------------------------------------------
    reg  [31:0] ld_val;
    wire [ 7:0] ld_b = m2_rdata >> {m2_addr[1:0], 3'b000};
    wire [15:0] ld_h = m2_addr[1] ? m2_rdata[31:16] : m2_rdata[15:0];
    always @(*) begin
        case (m2_f3)
            F3_LB  : ld_val = {{24{ld_b[7]}},  ld_b};
            F3_LH  : ld_val = {{16{ld_h[15]}}, ld_h};
            F3_LBU : ld_val = {24'h0, ld_b};
            F3_LHU : ld_val = {16'h0, ld_h};
            default: ld_val = m2_rdata;                 // lw
        endcase
    end

    assign m2_val = m2_ld ? ld_val : m2_res;
endmodule
