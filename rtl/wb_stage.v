`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// WB : register-file write and commit. An instruction commits when it leaves
// WB; only committed instructions change the processor state. The commit bus
// is read by the simulation checker only (synthesis removes what nothing on
// the chip reads).
////////////////////////////////////////////////////////////////////////////
module wb_stage (
    input             clk,
    input             rst_n,
    input             rst_p,
    input             gstall,
    // from MEM2
    input             m2_v,
    input      [31:0] m2_pc, m2_instr, m2_val, m2_addr, m2_wdata,
    input      [ 3:0] m2_wstrb,
    input      [ 4:0] m2_rd,
    input             m2_wr, m2_st, m2_ill,
    // WB pipeline register (fields read by other stages)
    output reg        wb_v,
    output reg [31:0] wb_pc,
    output reg [31:0] wb_val,
    output reg [ 4:0] wb_rd,
    output reg        wb_wr,
    // commit
    output            commit,
    output reg        exception,            // sticky: illegal instruction committed
    output     [31:0] c_instr,
    output            c_store,
    output     [31:0] c_addr,
    output     [31:0] c_sdata,
    output     [ 3:0] c_sstrb
);
    reg [31:0] wb_instr, wb_addr, wb_wdata;
    reg [ 3:0] wb_wstrb;
    reg        wb_st, wb_ill;

    always @(posedge clk) begin
        if (rst_p) wb_v <= 1'b0;
        else if (!gstall) begin
            wb_v     <= m2_v;
            wb_pc    <= m2_pc;
            wb_instr <= m2_instr;
            wb_val   <= m2_val;
            wb_addr  <= m2_addr;
            wb_wdata <= m2_wdata;
            wb_wstrb <= m2_wstrb;
            wb_rd    <= m2_rd;
            wb_wr    <= m2_wr;
            wb_st    <= m2_st;
            wb_ill   <= m2_ill;
        end
    end

    assign commit = wb_v && !gstall && !rst_p;

    always @(posedge clk) begin
        if (!rst_n)                 exception <= 1'b0;
        else if (commit && wb_ill)  exception <= 1'b1;
    end

    assign c_instr = wb_instr;
    assign c_store = wb_st;
    assign c_addr  = wb_addr;
    assign c_sdata = wb_wdata;
    assign c_sstrb = wb_wstrb;
endmodule
