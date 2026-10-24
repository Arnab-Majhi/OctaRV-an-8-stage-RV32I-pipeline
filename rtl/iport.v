`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// Instruction ports. All three share one interface with core8:
//   pc       : IF1 address (core register)
//   adv      : IF1 -> IF2 transfer at this edge
//   stall    : IF1 instruction not available yet
//   instr    : instruction for the IF2 stage (valid the cycle after adv,
//              held until the next adv)
////////////////////////////////////////////////////////////////////////////

// -------------------------------------------------------------------------
// 1-cycle on-chip instruction memory (block RAM), never stalls
// -------------------------------------------------------------------------
module iport_tcm #(
    parameter AW  = 14,
    parameter HEX = ""
)(
    input         clk,
    input         rst_n,
    input  [31:0] pc,
    input         adv,
    output        stall,
    output [31:0] instr
);
    localparam W = 1 << (AW - 2);
    (* ram_style = "block" *) reg [31:0] mem [0:W-1];
    initial if (HEX != "") $readmemh(HEX, mem);

    reg [31:0] dout;
    always @(posedge clk) dout <= mem[pc[AW-1:2]];   // always reads the IF1 address

    // hold the IF2 instruction while the pipeline does not advance
    reg [31:0] hold;
    reg        held;
    always @(posedge clk) begin
        if (!rst_n || adv) held <= 1'b0;
        else if (!held) begin hold <= dout; held <= 1'b1; end
    end

    assign instr = held ? hold : dout;
    assign stall = 1'b0;
endmodule
