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
