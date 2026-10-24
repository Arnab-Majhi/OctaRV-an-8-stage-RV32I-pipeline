`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// Data ports. All three share one interface with core8:
//   valid/load/store/addr/wdata/wstrb : MEM1 request
//   adv    : MEM1 -> MEM2 transfer at this edge (stores commit here)
//   stall  : request cannot complete -> global pipeline stall
//   rdata  : raw word for the load now in MEM2 (held until the next adv)
////////////////////////////////////////////////////////////////////////////

// -------------------------------------------------------------------------
// 1-cycle on-chip data memory (block RAM), never stalls
// -------------------------------------------------------------------------
module dport_tcm #(
    parameter AW  = 14,
    parameter HEX = ""
)(
    input         clk,
    input         rst_n,
    input         valid,
    input         load,
    input         store,
    input  [31:0] addr,
    input  [31:0] wdata,
    input  [ 3:0] wstrb,
    input         adv,
    output        stall,
    output [31:0] rdata
);
    localparam W = 1 << (AW - 2);
    (* ram_style = "block" *) reg [31:0] mem [0:W-1];
    initial if (HEX != "") $readmemh(HEX, mem);

    wire [AW-3:0] a  = addr[AW-1:2];
    wire          we = valid && store && adv;

    reg [31:0] dout;
    always @(posedge clk) begin
        if (we && wstrb[0]) mem[a][ 7: 0] <= wdata[ 7: 0];
        if (we && wstrb[1]) mem[a][15: 8] <= wdata[15: 8];
        if (we && wstrb[2]) mem[a][23:16] <= wdata[23:16];
        if (we && wstrb[3]) mem[a][31:24] <= wdata[31:24];
        dout <= mem[a];
    end

    reg [31:0] hold;
    reg        held;
    always @(posedge clk) begin
        if (!rst_n || adv) held <= 1'b0;
        else if (!held) begin hold <= dout; held <= 1'b1; end
    end

    assign rdata = held ? hold : dout;
    assign stall = 1'b0;
endmodule
