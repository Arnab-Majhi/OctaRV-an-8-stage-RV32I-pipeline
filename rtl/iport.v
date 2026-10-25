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


// -------------------------------------------------------------------------
// L1 instruction cache: direct-mapped, 16-byte lines, LINES lines.
// Tags in LUTRAM (checked in IF1), data in block RAM (read at IF1->IF2).
// -------------------------------------------------------------------------
module icache #(
    parameter AW    = 14,
    parameter LINES = 64
)(
    input             clk,
    input             rst_n,
    input      [31:0] pc,
    input             adv,
    input             redirect,
    output            stall,
    output     [31:0] instr,
    // main memory
    output reg        mreq,
    output reg [31:0] maddr,
    input             mrvalid,
    input      [31:0] mrdata,
    // events
    output            ev_access,
    output            ev_miss
);
    localparam IW = $clog2(LINES);
    localparam TW = AW - IW - 4;

    wire [IW-1:0] idx = pc[IW+3:4];
    wire [TW-1:0] tag = pc[AW-1:IW+4];

    (* ram_style = "distributed" *) reg [TW-1:0] tags [0:LINES-1];
    reg  [LINES-1:0] valid;
    wire hit = valid[idx] && (tags[idx] == tag);

    (* ram_style = "block" *) reg [31:0] data [0:LINES*4-1];
    reg  [31:0] dout;

    // refill state
    reg          busy;
    reg [IW-1:0] f_idx;
    reg [TW-1:0] f_tag;
    reg [ 1:0]   f_word;

    always @(posedge clk) begin
        if (busy && mrvalid) data[{f_idx, f_word}] <= mrdata;
        dout <= data[{idx, pc[3:2]}];
    end

    wire start = !busy && !hit && !redirect;

    always @(posedge clk) begin
        mreq <= 1'b0;
        if (!rst_n) begin
            busy  <= 1'b0;
            valid <= {LINES{1'b0}};
        end else if (start) begin
            busy       <= 1'b1;
            mreq       <= 1'b1;
            maddr      <= {pc[31:4], 4'h0};
            f_idx      <= idx;
            f_tag      <= tag;
            f_word     <= 2'd0;
            valid[idx] <= 1'b0;              // line is being overwritten
        end else if (busy && mrvalid) begin
            f_word <= f_word + 2'd1;
            if (f_word == 2'd3) begin
                busy         <= 1'b0;
                valid[f_idx] <= 1'b1;
            end
        end
    end

    always @(posedge clk)
        if (busy && mrvalid && f_word == 2'd3) tags[f_idx] <= f_tag;

    reg [31:0] hold;
    reg        held;
    always @(posedge clk) begin
        if (!rst_n || adv) held <= 1'b0;
        else if (!held) begin hold <= dout; held <= 1'b1; end
    end

    assign instr     = held ? hold : dout;
    assign stall     = !hit;
    
       assign ev_access = adv;
    assign ev_miss   = start && rst_n;
endmodule


// -------------------------------------------------------------------------
// Uncached instruction port: every fetch is a single-word main-memory read
// -------------------------------------------------------------------------
module iport_unc #(
    parameter AW = 14
)(
    input             clk,
    input             rst_n,
    input      [31:0] pc,
    input             adv,
    input             redirect,
    output            stall,
    output     [31:0] instr,
    output reg        mreq,
    output reg [31:0] maddr,
    input             mrvalid,
    input      [31:0] mrdata
);
    reg        bvalid, busy;
    reg [31:0] baddr, bdata, qaddr, instr_q;

    wire bhit = bvalid && (baddr[AW-1:2] == pc[AW-1:2]);

    always @(posedge clk) begin
        mreq <= 1'b0;
        if (!rst_n) begin
            bvalid <= 1'b0;
            busy   <= 1'b0;
        end else begin
            if (adv) bvalid <= 1'b0;              // word consumed
            if (!busy && !bhit && !redirect) begin
                mreq  <= 1'b1;
                maddr <= pc;
                qaddr <= pc;
                busy  <= 1'b1;
            end
            if (busy && mrvalid) begin
                busy   <= 1'b0;
                bvalid <= 1'b1;
                baddr  <= qaddr;
                bdata  <= mrdata;
            end
        end
    end

    always @(posedge clk) if (adv) instr_q <= bdata;

    assign stall = !bhit;
    assign instr = instr_q;
endmodule
