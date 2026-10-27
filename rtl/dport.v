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
// L1 data cache: direct-mapped, 16-byte lines, write-through,
// no-write-allocate, 4-entry write buffer.
// Tags in LUTRAM (checked in MEM1), data in block RAM (read at MEM1->MEM2).
// A load miss waits for the write buffer to drain, then refills the line.
// -------------------------------------------------------------------------
module dcache #(
    parameter AW    = 14,
    parameter LINES = 64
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
    // main memory
    output reg        mreq,
    output reg        mwe,
    output reg        mline,
    output reg [31:0] maddr,
    output reg [31:0] mwdata,
    output reg [ 3:0] mwstrb,
    input             mrvalid,
    input      [31:0] mrdata,
    input             mwack,
    // events
    output            ev_access,
    output            ev_miss
);
    localparam IW = $clog2(LINES);
    localparam TW = AW - IW - 4;

    wire [IW-1:0] idx = addr[IW+3:4];
    wire [TW-1:0] tag = addr[AW-1:IW+4];

    (* ram_style = "distributed" *) reg [TW-1:0] tags [0:LINES-1];
    reg  [LINES-1:0] lvalid;
    wire hit = lvalid[idx] && (tags[idx] == tag);

    // ---- write buffer -----------------------------------------------------
    reg [31:0] wb_a [0:3];
    reg [31:0] wb_d [0:3];
    reg [ 3:0] wb_s [0:3];
    reg [ 1:0] wb_rp, wb_wp;
    reg [ 2:0] wb_n;
    wire wb_empty = (wb_n == 3'd0);
    wire wb_full  = (wb_n == 3'd4);

    // ---- stall --------------------------------------------------------------
    assign stall = valid && ((load && !hit) || (store && wb_full));

    wire st_commit = valid && store && adv;
    wire st_hit    = st_commit && hit;

    // ---- refill / drain control ------------------------------------------
    reg          rbusy, dbusy;
    reg [IW-1:0] f_idx;
    reg [TW-1:0] f_tag;
    reg [ 1:0]   f_word;

    wire r_start = valid && load && !hit && !rbusy && !dbusy && wb_empty;
    wire d_start = !rbusy && !dbusy && !wb_empty && !r_start;
    wire wb_pop  = dbusy && mwack;
    wire wb_push = st_commit;

    // ---- data array -------------------------------------------------------
    (* ram_style = "block" *) reg [31:0] data [0:LINES*4-1];
    reg  [31:0] dout;
    wire [IW+1:0] waddr = (rbusy && mrvalid) ? {f_idx, f_word} : {idx, addr[3:2]};
    wire [31:0]   wdat  = (rbusy && mrvalid) ? mrdata : wdata;
    wire [ 3:0]   wen   = (rbusy && mrvalid) ? 4'hF : (st_hit ? wstrb : 4'h0);

    always @(posedge clk) begin
        if (wen[0]) data[waddr][ 7: 0] <= wdat[ 7: 0];
        if (wen[1]) data[waddr][15: 8] <= wdat[15: 8];
        if (wen[2]) data[waddr][23:16] <= wdat[23:16];
        if (wen[3]) data[waddr][31:24] <= wdat[31:24];
        dout <= data[{idx, addr[3:2]}];
    end

    always @(posedge clk)
        if (rbusy && mrvalid && f_word == 2'd3) tags[f_idx] <= f_tag;

    always @(posedge clk) begin
        mreq <= 1'b0;
        if (!rst_n) begin
            rbusy  <= 1'b0;
            dbusy  <= 1'b0;
            lvalid <= {LINES{1'b0}};
            wb_rp  <= 2'd0;
            wb_wp  <= 2'd0;
            wb_n   <= 3'd0;
        end else begin
            // refill
            if (r_start) begin
                rbusy       <= 1'b1;
                mreq        <= 1'b1;
                mwe         <= 1'b0;
                mline       <= 1'b1;
                maddr       <= {addr[31:4], 4'h0};
                f_idx       <= idx;
                f_tag       <= tag;
                f_word      <= 2'd0;
                lvalid[idx] <= 1'b0;
            end else if (rbusy && mrvalid) begin
                f_word <= f_word + 2'd1;
                if (f_word == 2'd3) begin
                    rbusy         <= 1'b0;
                    lvalid[f_idx] <= 1'b1;
                end
            end
            // drain one buffered store
            if (d_start) begin
                dbusy  <= 1'b1;
                mreq   <= 1'b1;
                mwe    <= 1'b1;
                mline  <= 1'b0;
                maddr  <= wb_a[wb_rp];
                mwdata <= wb_d[wb_rp];
                mwstrb <= wb_s[wb_rp];
            end else if (wb_pop) begin
                dbusy <= 1'b0;
            end
            // buffer pointers
            if (wb_push) wb_wp <= wb_wp + 2'd1;
            if (wb_pop)  wb_rp <= wb_rp + 2'd1;
            wb_n <= wb_n + {2'b00, wb_push} - {2'b00, wb_pop};
        end
    end

    always @(posedge clk)
        if (wb_push) begin
            wb_a[wb_wp] <= addr;
            wb_d[wb_wp] <= wdata;
            wb_s[wb_wp] <= wstrb;
        end

    reg [31:0] hold;
    reg        held;
    always @(posedge clk) begin
        if (!rst_n || adv) held <= 1'b0;
        else if (!held) begin hold <= dout; held <= 1'b1; end
    end

    assign rdata     = held ? hold : dout;
    
     assign ev_access = valid && (load || store) && adv;
    assign ev_miss   = r_start | (st_commit && !hit);   // load refills + store misses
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
