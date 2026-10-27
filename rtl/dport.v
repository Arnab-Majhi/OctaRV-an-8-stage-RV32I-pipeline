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


// -------------------------------------------------------------------------
// Uncached data port: every load/store waits for main memory
// -------------------------------------------------------------------------
module dport_unc #(
    parameter AW = 14
)(
    input             clk,
    input             rst_n,
    input             valid,
    input             load,
    input             store,
    input      [31:0] addr,
    input      [31:0] wdata,
    input      [ 3:0] wstrb,
    input             adv,
    output            stall,
    output     [31:0] rdata,
    output reg        mreq,
    output reg        mwe,
    output reg [31:0] maddr,
    output reg [31:0] mwdata,
    output reg [ 3:0] mwstrb,
    input             mrvalid,
    input      [31:0] mrdata,
    input             mwack
);
    wire want = valid && (load || store);
    reg  done, busy;
    reg  [31:0] rd_q, out_q;

    assign stall = want && !done;

    always @(posedge clk) begin
        mreq <= 1'b0;
        if (!rst_n) begin
            done <= 1'b0;
            busy <= 1'b0;
        end else begin
            if (adv) done <= 1'b0;
            if (!busy && want && !done) begin
                busy   <= 1'b1;
                mreq   <= 1'b1;
                mwe    <= store;
                maddr  <= addr;
                mwdata <= wdata;
                mwstrb <= wstrb;
            end
            if (busy && (mrvalid || mwack)) begin
                busy <= 1'b0;
                done <= 1'b1;
                if (mrvalid) rd_q <= mrdata;
            end
        end
    end

    always @(posedge clk) if (adv) out_q <= rd_q;
    assign rdata = out_q;
endmodule
