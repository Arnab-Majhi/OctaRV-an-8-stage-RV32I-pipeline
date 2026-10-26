`timescale 1ns/1ps
// Branch prediction unit: direct-mapped BTB with a 2-bit saturating counter
// per entry. Looked up in IF1 (async LUTRAM read), updated from EX2.
//   predict taken = hit && (uncond || ctr[1])
//   uncond = JAL/JALR (always taken, target from the BTB)
module bpu #(
    parameter BITS = 6                       // 2^BITS entries
)(
    input             clk,
    input             rst_n,
    // lookup (IF1)
    input      [31:0] pc,
    output            hit,
    output     [ 1:0] ctr,
    output     [31:0] tgt,
    output            uncond,
    // update (EX2)
    input             upd,
    input             upd_inval,
    input      [31:0] upd_pc,
    input      [31:0] upd_tgt,
    input      [ 1:0] upd_ctr,
    input             upd_uncond
);
    localparam N  = 1 << BITS;
    localparam TW = 10;                      // partial tag: pc[BITS+2 +: TW]

    // entry = {uncond, ctr[1:0], tag[TW-1:0], target[31:2]}
    localparam EW = 1 + 2 + TW + 30;
    (* ram_style = "distributed" *) reg [EW-1:0] tab [0:N-1];
    reg [N-1:0] valid;

    wire [BITS-1:0] idx   = pc[BITS+1:2];
    wire [TW-1:0]   tag   = pc[BITS+2 +: TW];
    wire [EW-1:0]   e     = tab[idx];

    assign hit    = valid[idx] && (e[TW+29:30] == tag);
    assign uncond = e[EW-1];
    assign ctr    = e[EW-2:EW-3];
    assign tgt    = {e[29:0], 2'b00};

    wire [BITS-1:0] uidx = upd_pc[BITS+1:2];
    wire [TW-1:0]   utag = upd_pc[BITS+2 +: TW];

    always @(posedge clk)
        if (upd && !upd_inval)
            tab[uidx] <= {upd_uncond, upd_ctr, utag, upd_tgt[31:2]};

    always @(posedge clk) begin
        if (!rst_n)   valid <= {N{1'b0}};
        else if (upd) valid[uidx] <= !upd_inval;
    end
endmodule
