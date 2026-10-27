`timescale 1ns/1ps
// -------------------------------------------------------------------------
// L1 data cache, write-back + write-allocate (default D-cache)
//   direct-mapped, 16-byte lines, LINES lines
//   tags/valid/dirty checked in MEM1 (LUTRAM + flops), data in block RAM
//   load or store miss -> (write back the dirty victim line as one 4-word
//   burst) -> refill the line -> the access then hits
//   stores that hit only update the cache and set the dirty bit
// Same core-side interface as dcache (write-through).
// -------------------------------------------------------------------------
module dcache_wb #(
    parameter AW    = 14,
    parameter LINES = 64
)(
    input              clk,
    input              rst_n,
    input              valid,
    input              load,
    input              store,
    input       [31:0] addr,
    input       [31:0] wdata,
    input       [ 3:0] wstrb,
    input              adv,
    input       [31:0] next_addr,            // EX2 address = next MEM1 access
    output             stall,
    output      [31:0] rdata,
    // main memory
    output reg         mreq,
    output reg         mwe,
    output reg         mline,
    output reg  [31:0] maddr,
    output reg [127:0] mwline,
    input              mrvalid,
    input       [31:0] mrdata,
    input              mwack,
    // events
    output             ev_access,
    output             ev_miss,
    output             ev_wb                 // dirty line written back
);
    localparam IW = $clog2(LINES);
    localparam TW = AW - IW - 4;

    wire [IW-1:0] idx = addr[IW+3:4];
    wire [TW-1:0] tag = addr[AW-1:IW+4];

    (* ram_style = "distributed" *) reg [TW-1:0] tags [0:LINES-1];
    reg  [LINES-1:0] lvalid, dirty;

    localparam S_IDLE = 2'd0, S_EVRD = 2'd1, S_EVWR = 2'd2, S_RF = 2'd3;
    reg  [1:0]    st;

    // Tag lookup one stage early (timing): the access now in EX2 is looked up
    // and the result registered as it moves into MEM1, so the MEM1 stall
    // (which reaches every pipeline register) starts at a flip-flop.
    // Tags only change while MEM1 is stalled on a miss, and the lookup is
    // captured on the next advance, so it always sees the current tags; the
    // refill of the MEM1 line itself sets the flag directly.
    wire [IW-1:0] nidx = next_addr[IW+3:4];
    wire [TW-1:0] ntag = next_addr[AW-1:IW+4];
    wire          nhit = lvalid[nidx] && (tags[nidx] == ntag);
    reg           hit;
    wire          refill_done;
    always @(posedge clk) begin
        if (!rst_n)           hit <= 1'b0;
        else if (adv)         hit <= nhit;
        else if (refill_done) hit <= 1'b1;
    end

    wire miss = valid && (load || store) && !hit;
    assign stall = miss;

    reg  [IW-1:0] f_idx;
    reg  [TW-1:0] f_tag, v_tag;
    reg  [1:0]    f_word;
    reg  [2:0]    vcnt;
    reg  [31:0]   vbuf [0:2];

    wire start  = (st == S_IDLE) && miss;
    wire st_hit = valid && store && adv && hit;

    // ---- data array: port A reads (MEM1 address, or victim words while
    //      evicting), port B writes (store hits, refill beats) -------------
    (* ram_style = "block" *) reg [31:0] data [0:LINES*4-1];
    reg  [31:0]   dout;
    wire [IW+1:0] raddr = (st == S_EVRD) ? {f_idx, vcnt[1:0]} : {idx, addr[3:2]};
    wire          fill  = (st == S_RF) && mrvalid;
    assign refill_done = fill && (f_word == 2'd3);
    wire [IW+1:0] waddr = fill ? {f_idx, f_word} : {idx, addr[3:2]};
    wire [31:0]   wdat  = fill ? mrdata : wdata;
    wire [ 3:0]   wen   = fill ? 4'hF : (st_hit ? wstrb : 4'h0);

    always @(posedge clk) begin
        if (wen[0]) data[waddr][ 7: 0] <= wdat[ 7: 0];
        if (wen[1]) data[waddr][15: 8] <= wdat[15: 8];
        if (wen[2]) data[waddr][23:16] <= wdat[23:16];
        if (wen[3]) data[waddr][31:24] <= wdat[31:24];
        dout <= data[raddr];
    end

    always @(posedge clk)
        if (fill && f_word == 2'd3) tags[f_idx] <= f_tag;

    always @(posedge clk) begin
        mreq <= 1'b0;
        if (!rst_n) begin
            st     <= S_IDLE;
            lvalid <= {LINES{1'b0}};
            dirty  <= {LINES{1'b0}};
        end else begin
            if (st_hit) dirty[idx] <= 1'b1;
            case (st)
                S_IDLE: if (start) begin
                    f_idx  <= idx;
                    f_tag  <= tag;
                    f_word <= 2'd0;
                    if (lvalid[idx] && dirty[idx]) begin
                        st    <= S_EVRD;                 // write the victim back first
                        v_tag <= tags[idx];
                        vcnt  <= 3'd0;
                    end else begin
                        st          <= S_RF;
                        mreq        <= 1'b1;
                        mwe         <= 1'b0;
                        mline       <= 1'b1;
                        maddr       <= {addr[31:4], 4'h0};
                        lvalid[idx] <= 1'b0;
                    end
                end
                S_EVRD: begin                            // read 4 victim words (1-cycle BRAM)
                    vcnt <= vcnt + 3'd1;
                    if (vcnt != 3'd0 && vcnt != 3'd4) vbuf[vcnt - 3'd1] <= dout;
                    if (vcnt == 3'd4) begin
                        st     <= S_EVWR;
                        mreq   <= 1'b1;
                        mwe    <= 1'b1;
                        mline  <= 1'b1;
                        maddr  <= {{(32-AW){1'b0}}, v_tag, f_idx, 4'h0};
                        mwline <= {dout, vbuf[2], vbuf[1], vbuf[0]};
                    end
                end
                S_EVWR: if (mwack) begin                 // victim written: refill
                    st            <= S_RF;
                    mreq          <= 1'b1;
                    mwe           <= 1'b0;
                    mline         <= 1'b1;
                    maddr         <= {addr[31:4], 4'h0};
                    lvalid[f_idx] <= 1'b0;
                    dirty[f_idx]  <= 1'b0;
                end
                S_RF: if (mrvalid) begin
                    f_word <= f_word + 2'd1;
                    if (f_word == 2'd3) begin
                        st            <= S_IDLE;
                        lvalid[f_idx] <= 1'b1;
                        dirty[f_idx]  <= 1'b0;
                    end
                end
            endcase
        end
    end

    reg [31:0] hold;
    reg        held;
    always @(posedge clk) begin
        if (!rst_n || adv) held <= 1'b0;
        else if (!held) begin hold <= dout; held <= 1'b1; end
    end

    assign rdata     = held ? hold : dout;
   
   assign ev_access = valid && (load || store) && adv;
    assign ev_miss   = start;
    assign ev_wb     = start && lvalid[idx] && dirty[idx];
endmodule
