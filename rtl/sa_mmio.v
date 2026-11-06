`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// sa_mmio: the accelerator as seen by the CPU (docs/mmio_map.md).
// Same timing as a data port that never stalls: a store is written at the edge
// where it leaves MEM1 (adv), a load's word is ready in MEM2 and held until
// the next adv.
//   0x00 CTRL (W, bit 0 = START)  0x04 STATUS (bit 0 DONE, bit 1 BUSY)
//   0x08 CYCLES  0x0C USER  0x10-0x1C A rows  0x20-0x2C B rows  0x40-0x7C C
// While BUSY, A and B cannot be written and START is ignored.
////////////////////////////////////////////////////////////////////////////
module sa_mmio (
    input             clk,
    input             rst_n,
    input             valid,
    input             store,
    input      [ 7:0] addr,
    input      [31:0] wdata,
    input      [ 3:0] wstrb,
    input             adv,
    output reg [31:0] rdata,
    output     [31:0] cycles,
    output reg [31:0] user
);
    wire [5:0] off = addr[7:2];
    wire       we  = valid && store && adv;

    reg [31:0] a [0:3];
    reg [31:0] b [0:3];
    (* ram_style = "distributed" *) reg [31:0] c_buf [0:15];

    wire        busy, done, c_we;
    wire [ 3:0] c_idx;
    wire [31:0] c_data;

    sa_top u_sa (
        .clk(clk), .rst_n(rst_n),
        .start(we && (off == 6'd0) && wstrb[0] && wdata[0]),
        .a_flat({a[3], a[2], a[1], a[0]}),
        .b_flat({b[3], b[2], b[1], b[0]}),
        .busy(busy), .done(done), .cycles(cycles),
        .c_we(c_we), .c_idx(c_idx), .c_data(c_data));

    integer n;
    initial for (n = 0; n < 16; n = n + 1) c_buf[n] = 32'h0;

    always @(posedge clk) if (c_we) c_buf[c_idx] <= c_data;

    always @(posedge clk) begin
        if (!rst_n) begin
            user <= 32'h0;
            for (n = 0; n < 4; n = n + 1) begin
                a[n] <= 32'h0;
                b[n] <= 32'h0;
            end
        end else if (we) begin
            for (n = 0; n < 4; n = n + 1) begin
                if (off == 6'd3) begin
                    if (wstrb[n]) user[8*n +: 8] <= wdata[8*n +: 8];
                end else if (!busy && off[5:2] == 4'd1) begin
                    if (wstrb[n]) a[off[1:0]][8*n +: 8] <= wdata[8*n +: 8];
                end else if (!busy && off[5:2] == 4'd2) begin
                    if (wstrb[n]) b[off[1:0]][8*n +: 8] <= wdata[8*n +: 8];
                end
            end
        end
    end

    reg [31:0] rd;
    always @* begin
        rd = 32'h0;
        if (off[5:4] == 2'b01)      rd = c_buf[off[3:0]];
        else if (off[5:2] == 4'd1)  rd = a[off[1:0]];
        else if (off[5:2] == 4'd2)  rd = b[off[1:0]];
        else if (off == 6'd1)       rd = {30'h0, busy, done};
        else if (off == 6'd2)       rd = cycles;
        else if (off == 6'd3)       rd = user;
    end

    always @(posedge clk) if (adv) rdata <= rd;
endmodule
