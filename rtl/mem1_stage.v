`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// MEM1 : data-memory request. No logic: the MEM1 register drives the data
// port directly, so the memory gets almost the whole clock cycle. A store is
// written at the edge where it leaves MEM1 (m1_adv_o).
////////////////////////////////////////////////////////////////////////////
module mem1_stage (
    input             clk,
    input             rst_p,
    input             gstall,
    // from EX2
    input             ex2_v,
    input      [31:0] ex2_pc, ex2_instr, ex2_res, ex2_addr, ex2_sdat,
    input      [31:0] st_data,
    input      [ 3:0] st_strb,
    input      [ 4:0] ex2_rd,
    input             ex2_wr, ex2_ld, ex2_st, ex2_ill,
    input      [ 2:0] ex2_f3,
    // MEM1 pipeline register
    output reg        m1_v,
    output reg [31:0] m1_pc,
    output reg [31:0] m1_instr,
    output reg [31:0] m1_res,
    output reg [31:0] m1_addr,
    output reg [31:0] m1_wdata,
    output reg [ 3:0] m1_wstrb,
    output reg [ 4:0] m1_rd,
    output reg        m1_wr,
    output reg        m1_ld,
    output reg        m1_st,
    output reg        m1_ill,
    output reg [ 2:0] m1_f3,
    // data port
    output            m1_valid_o,
    output            m1_load_o,
    output            m1_store_o,
    output     [31:0] m1_addr_o,
    output     [31:0] m1_wdata_o,
    output     [ 3:0] m1_wstrb_o,
    output            m1_adv_o              // MEM1 -> MEM2 transfer at this edge
);
    reg [31:0] m1_sdat;

    always @(posedge clk) begin
        if (rst_p) m1_v <= 1'b0;
        else if (!gstall) begin
            m1_v     <= ex2_v;
            m1_pc    <= ex2_pc;
            m1_instr <= ex2_instr;
            m1_res   <= ex2_res;
            m1_addr  <= ex2_addr;
            m1_wdata <= st_data;
            m1_wstrb <= st_strb;
            m1_sdat  <= ex2_sdat;
            m1_rd    <= ex2_rd;
            m1_wr    <= ex2_wr;
            m1_ld    <= ex2_ld;
            m1_st    <= ex2_st;
            m1_f3    <= ex2_f3;
            m1_ill   <= ex2_ill;
        end
    end

    assign m1_valid_o = m1_v && !rst_p;
    assign m1_load_o  = m1_ld;
    assign m1_store_o = m1_st;
    assign m1_addr_o  = m1_addr;
    assign m1_wdata_o = m1_wdata;
    assign m1_wstrb_o = m1_wstrb;
    assign m1_adv_o   = !gstall && !rst_p;
endmodule
