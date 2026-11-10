`timescale 1ns/1ps
// p3: clean rewrite of the 3-stage baseline (same stages, same memories,
// same 2-cycle branch penalty, same ports as baseline3/pipeline.v).
//
//   IF/ID : PC -> instruction memory; the next cycle the instruction is
//           decoded into the ID/EX register
//   EX    : register-file read + bypass from WB, ALU, branch decision -> PC,
//           data-memory address (load data arrives in WB)
//   WB    : load alignment, register-file write, store written to memory
module pipe #(parameter [31:0] RESET = 32'h0000_0000) (
    input             clk, reset, stall,
    output reg        exception,
    output     [31:0] pc_out,
    input             inst_mem_is_valid,
    input      [31:0] inst_mem_read_data,
    input      [31:0] dmem_read_data_temp,
    input             dmem_write_valid, dmem_read_valid,
    output     [31:0] inst_mem_address,
    output            dmem_read_ready,
    output     [31:0] dmem_read_address,
    output            dmem_write_ready,
    output     [31:0] dmem_write_address,
    output     [31:0] dmem_write_data,
    output     [ 3:0] dmem_write_byte
);
    wire        redirect;
    wire [31:0] tgt;

    // ======================= IF/ID =========================================
    reg  [31:0] pc_f;                 // fetch PC, address of the instruction memory
    reg         f_v;                  // the memory output holds a valid instruction
    reg  [31:0] f_pc;                 // and this is its PC
    assign inst_mem_address = pc_f;
    assign pc_out = pc_f;
    always @(posedge clk or negedge reset)
        if (!reset) begin pc_f <= RESET; f_v <= 1'b0; f_pc <= 32'h0; end
        else begin
            pc_f <= redirect ? tgt : pc_f + 32'd4;
            f_v  <= !redirect;
            f_pc <= pc_f;
        end

    wire [ 4:0] d_rs1, d_rs2, d_rd;
    wire [31:0] d_imm;
    wire        d_lui, d_auipc, d_jal, d_jalr, d_br, d_ld, d_st, d_opi, d_opr;
    wire [ 2:0] d_f3, d_af3;
    wire        d_sub, d_sra, d_wr, d_use1, d_use2, d_ill;
    dec u_dec (.i(inst_mem_read_data), .rs1(d_rs1), .rs2(d_rs2), .rd(d_rd), .imm(d_imm),
        .lui(d_lui), .auipc(d_auipc), .jal(d_jal), .jalr(d_jalr), .br(d_br), .ld(d_ld),
        .st(d_st), .opi(d_opi), .opr(d_opr), .f3(d_f3), .af3(d_af3), .sub(d_sub),
        .sra(d_sra), .wr(d_wr), .use1(d_use1), .use2(d_use2), .ill(d_ill));

    // ID/EX register
    reg         x_v, x_lui, x_auipc, x_jal, x_jalr, x_br, x_ld, x_st, x_opi, x_sub, x_sra, x_wr, x_ill;
    reg  [ 4:0] x_rs1, x_rs2, x_rd;
    reg  [ 2:0] x_f3, x_af3;
    reg  [31:0] x_imm, x_pc;
    always @(posedge clk or negedge reset)
        if (!reset) x_v <= 1'b0;
        else begin
            x_v <= f_v && !redirect;
            x_pc <= f_pc;   x_imm <= d_imm;  x_rs1 <= d_rs1; x_rs2 <= d_rs2; x_rd <= d_rd;
            x_lui <= d_lui; x_auipc <= d_auipc; x_jal <= d_jal; x_jalr <= d_jalr;
            x_br <= d_br;   x_ld <= d_ld;    x_st <= d_st;   x_opi <= d_opi;
            x_f3 <= d_f3;   x_af3 <= d_af3;  x_sub <= d_sub; x_sra <= d_sra;
            x_wr <= d_wr;   x_ill <= d_ill;
        end

    // ======================= EX ============================================
    reg  [31:0] regs [1:31];
    reg         w_v, w_wr, w_ld, w_st;
    reg  [ 4:0] w_rd;
    reg  [ 2:0] w_f3;
    reg  [31:0] w_res, w_addr, w_sdata;
    reg  [ 3:0] w_strb;
    wire [31:0] wb_val;

    wire h1 = w_v && w_wr && w_rd == x_rs1;
    wire h2 = w_v && w_wr && w_rd == x_rs2;
    wire [31:0] rv1 = (x_rs1 == 5'd0) ? 32'h0 : h1 ? wb_val : regs[x_rs1];
    wire [31:0] rv2 = (x_rs2 == 5'd0) ? 32'h0 : h2 ? wb_val : regs[x_rs2];

    wire [31:0] a = x_lui ? 32'h0 : x_auipc ? x_pc : rv1;
    wire [31:0] b = (x_opi || x_lui || x_auipc) ? x_imm : rv2;
    wire [31:0] alu_res;
    wire        cond;
    alu u_alu (.a(a), .b(b), .af3(x_af3), .sub(x_sub), .sra(x_sra), .bf3(x_f3),
               .res(alu_res), .cond(cond));

    wire [31:0] addr = rv1 + x_imm;
    assign tgt      = x_jalr ? {addr[31:1], 1'b0} : x_pc + x_imm;
    assign redirect = x_v && (x_jal || x_jalr || (x_br && cond));
    wire [31:0] res = (x_jal || x_jalr) ? x_pc + 32'd4 : alu_res;

    assign dmem_read_ready   = x_v && x_ld;
    assign dmem_read_address = addr;
    wire [31:0] sdata; wire [3:0] sstrb;
    stf u_stf (.d(rv2), .f3(x_f3), .a(addr[1:0]), .data(sdata), .strb(sstrb));

    // EX/WB register
    always @(posedge clk or negedge reset)
        if (!reset) begin w_v <= 1'b0; exception <= 1'b0; end
        else begin
            w_v <= x_v;
            w_wr <= x_wr;  w_ld <= x_ld;  w_st <= x_st;  w_rd <= x_rd;  w_f3 <= x_f3;
            w_res <= res;  w_addr <= addr; w_sdata <= sdata; w_strb <= sstrb;
            exception <= x_v && x_ill;
        end

    // ======================= WB ============================================
    wire [31:0] ldv;
    ldal u_ldal (.w(dmem_read_data_temp), .f3(w_f3), .a(w_addr[1:0]), .v(ldv));
    assign wb_val = w_ld ? ldv : w_res;

    assign dmem_write_ready   = w_v && w_st;
    assign dmem_write_address = w_addr;
    assign dmem_write_data    = w_sdata;
    assign dmem_write_byte    = w_strb;

    integer k;
    always @(posedge clk or negedge reset)
        if (!reset) for (k = 1; k < 32; k = k + 1) regs[k] <= 32'h0;
        else if (w_v && w_wr) regs[w_rd] <= wb_val;

    // register-write port for the checker
    wire        rfw_en  = w_v && w_wr;
    wire [ 4:0] rfw_rd  = w_rd;
    wire [31:0] rfw_val = wb_val;
endmodule
