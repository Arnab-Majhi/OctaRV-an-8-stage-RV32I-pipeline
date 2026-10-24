`timescale 1ns/1ps
// Main-memory model with a configurable access latency (stands in for DDR2).
// Synthesizable: block RAM + a delay counter.
//
//   req (1 cycle, accepted only when !busy)
//     line=1, we=0 : read the 4 words of the 16-byte line containing addr
//     line=1, we=1 : write the 4 words of wline to that line (write-back)
//     line=0       : read (we=0) or write (we=1, wstrb) one word
//   LATENCY cycles after the request is accepted the first word is
//   transferred; further words of a line follow on consecutive cycles
//   (a burst, like DDR). Reads return words with rvalid, a write ends with
//   a one-cycle wack.
module slow_mem #(
    parameter AW       = 14,                 // log2(bytes)
    parameter LATENCY  = 25,                 // >= 1
    parameter WRITABLE = 1,
    parameter HEX      = ""
)(
    input              clk,
    input              rst_n,
    input              req,
    input              we,
    input              line,
    input       [31:0] addr,
    input       [31:0] wdata,
    input       [ 3:0] wstrb,
    input      [127:0] wline,
    output             busy,
    output reg         rvalid,
    output reg  [31:0] rdata,
    output reg         wack
);
    localparam W = 1 << (AW - 2);

    reg [31:0] mem [0:W-1];
    initial if (HEX != "") $readmemh(HEX, mem);

    reg          active;
    reg [ 7:0]   cnt;
    reg          we_q;
    reg [AW-3:0] wa;
    reg [ 1:0]   beat, last;
    reg [127:0]  wl;
    reg [31:0]   wd;
    reg [ 3:0]   ws;

    assign busy = active;

    wire        go   = active && (cnt == 8'd0);
    wire        wr   = go && we_q && (WRITABLE != 0);
    wire        rd   = go && !we_q;
    wire [31:0] wdat = (last != 2'd0) ? wl[32*beat +: 32] : wd;
    wire [ 3:0] wstb = (last != 2'd0) ? 4'hF : ws;

    // memory array (own block so Vivado infers block RAM)
    always @(posedge clk) begin
        if (wr) begin
            if (wstb[0]) mem[wa][ 7: 0] <= wdat[ 7: 0];
            if (wstb[1]) mem[wa][15: 8] <= wdat[15: 8];
            if (wstb[2]) mem[wa][23:16] <= wdat[23:16];
            if (wstb[3]) mem[wa][31:24] <= wdat[31:24];
        end
        if (rd) rdata <= mem[wa];
    end

    always @(posedge clk) begin
        rvalid <= 1'b0;
        wack   <= 1'b0;
        if (!rst_n) begin
            active <= 1'b0;
        end else if (!active) begin
            if (req) begin
                active <= 1'b1;
                cnt    <= LATENCY - 1;
                we_q   <= we;
                wa     <= line ? {addr[AW-1:4], 2'b00} : addr[AW-1:2];
                last   <= line ? 2'd3 : 2'd0;
                beat   <= 2'd0;
                wl     <= wline;
                wd     <= wdata;
                ws     <= wstrb;
            end
        end else if (cnt != 8'd0) begin
            cnt <= cnt - 8'd1;
        end else begin                              // one word per cycle
            if (!we_q) rvalid <= 1'b1;
            if (beat == last) begin
                active <= 1'b0;
                if (we_q) wack <= 1'b1;
            end
            beat <= beat + 2'd1;
            wa   <= wa + 1'b1;
        end
    end
endmodule
