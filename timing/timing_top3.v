`timescale 1ns/1ps
// Timing wrapper (from the original 3-stage measurement): CPU + IMEM + DMEM all on the real clock.
// IMEM gets a write port so synthesis can't constant-fold the program.
module timing_imem (
  input clk, input we, input [9:0] waddr, input [31:0] wdata,
  input [31:0] pc, output reg [31:0] instr);
  (* ram_style = "block" *) reg [31:0] imem [0:1023];
  initial $readmemh("imem.hex", imem);
  always @(posedge clk) begin
    if (we) imem[waddr] <= wdata;
    instr <= imem[pc[11:2]];
  end
endmodule

module timing_top3 (
  input clk, input reset,
  input imem_we, input [9:0] imem_waddr, input [31:0] imem_wdata,
  output exception, output [31:0] pc_out,
  output [31:0] dbg_waddr, output [31:0] dbg_wdata, output [3:0] dbg_wstrb);
  wire [31:0] inst_mem_read_data, inst_mem_address, dmem_read_data,
              dmem_read_address, dmem_write_address, dmem_write_data;
  wire dmem_read_ready, dmem_write_ready; wire [3:0] dmem_write_byte;
  pipe pipe_u (.clk(clk), .reset(reset), .stall(1'b0), .exception(exception), .pc_out(pc_out),
    .inst_mem_is_valid(1'b1), .inst_mem_read_data(inst_mem_read_data),
    .dmem_read_data_temp(dmem_read_data), .dmem_write_valid(1'b1), .dmem_read_valid(1'b1),
    .inst_mem_address(inst_mem_address), .dmem_read_ready(dmem_read_ready),
    .dmem_read_address(dmem_read_address), .dmem_write_ready(dmem_write_ready),
    .dmem_write_address(dmem_write_address), .dmem_write_data(dmem_write_data),
    .dmem_write_byte(dmem_write_byte));
  timing_imem IMEM (.clk(clk), .we(imem_we), .waddr(imem_waddr), .wdata(imem_wdata),
    .pc(inst_mem_address), .instr(inst_mem_read_data));
  data_mem DMEM (.clk(clk), .re(dmem_read_ready), .raddr(dmem_read_address), .rdata(dmem_read_data),
    .we(dmem_write_ready), .waddr(dmem_write_address), .wdata(dmem_write_data), .wstrb(dmem_write_byte));
  assign dbg_waddr = dmem_write_address; assign dbg_wdata = dmem_write_data; assign dbg_wstrb = dmem_write_byte;
endmodule
