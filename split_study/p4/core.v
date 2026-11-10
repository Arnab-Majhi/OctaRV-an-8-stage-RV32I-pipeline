`timescale 1ns/1ps
// p4 = p3 with EX split in two (step 1 of the split study).
// p3's longest stage was EX: register read -> ALU -> branch -> PC (10.27 ns).
// The register read moves into its own stage:
//
//   IF/ID : PC -> instruction memory, decode
//   RR    : register-file read, bypass from WB, operand select (new)
//   EX    : forwarding from WB (instruction just ahead), ALU, branch -> PC,
//           data-memory address
//   WB    : load alignment, register-file write, store written to memory
//
// Cost: branches resolve one stage later -> 3-cycle penalty (was 2).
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
    reg  [31:0] pc_f;
    reg         f_v;
    reg  [31:0] f_pc;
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

    // ID/RR register
    reg         x_v, x_lui, x_auipc, x_jal, x_jalr, x_br, x_ld, x_st, x_opi, x_sub, x_sra, x_wr, x_ill, x_use1, x_use2;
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
            x_wr <= d_wr;   x_ill <= d_ill;  x_use1 <= d_use1; x_use2 <= d_use2;
        end

    // ======================= RR ============================================
    reg  [31:0] regs [1:31];
    reg         e_v, e_jal, e_jalr, e_br, e_ld, e_st, e_sub, e_sra, e_wr, e_ill, e_f1, e_f2;
    reg  [ 4:0] e_rd;
    reg  [ 2:0] e_f3, e_af3;
    reg  [31:0] e_a, e_b, e_rv1, e_imm, e_pc;
    reg         w_v, w_wr, w_ld, w_st;
    reg  [ 4:0] w_rd;
    reg  [ 2:0] w_f3;
    reg  [31:0] w_res, w_addr, w_sdata;
    reg  [ 3:0] w_strb;
    wire [31:0] wb_val;

    // bypass from WB (the instruction two ahead)
    wire h1 = w_v && w_wr && w_rd == x_rs1;
    wire h2 = w_v && w_wr && w_rd == x_rs2;
    wire [31:0] rv1 = (x_rs1 == 5'd0) ? 32'h0 : h1 ? wb_val : regs[x_rs1];
    wire [31:0] rv2 = (x_rs2 == 5'd0) ? 32'h0 : h2 ? wb_val : regs[x_rs2];
    // the instruction just ahead (now in EX) is forwarded later, in EX, from WB
    wire f1 = x_use1 && e_v && e_wr && e_rd == x_rs1;
    wire f2 = x_use2 && e_v && e_wr && e_rd == x_rs2;

    always @(posedge clk or negedge reset)
        if (!reset) e_v <= 1'b0;
        else begin
            e_v   <= x_v && !redirect;
            e_a   <= x_lui ? 32'h0 : x_auipc ? x_pc : rv1;
            e_b   <= (x_opi || x_lui || x_auipc) ? x_imm : rv2;
            e_f1  <= f1;     e_f2 <= f2;
            e_imm <= x_imm;  e_pc <= x_pc;  e_rd <= x_rd;
            e_jal <= x_jal;  e_jalr <= x_jalr; e_br <= x_br; e_ld <= x_ld; e_st <= x_st;
            e_f3  <= x_f3;   e_af3 <= x_af3; e_sub <= x_sub; e_sra <= x_sra;
            e_wr  <= x_wr;   e_ill <= x_ill;
        end

    // ======================= EX ============================================
    wire [31:0] a = e_f1 ? wb_val : e_a;
    wire [31:0] b = e_f2 ? wb_val : e_b;
    wire [31:0] alu_res;
    wire        cond;
    alu u_alu (.a(a), .b(b), .af3(e_af3), .sub(e_sub), .sra(e_sra), .bf3(e_f3),
               .res(alu_res), .cond(cond));

    wire [31:0] addr = a + e_imm;
    assign tgt      = e_jalr ? {addr[31:1], 1'b0} : e_pc + e_imm;
    assign redirect = e_v && (e_jal || e_jalr || (e_br && cond));
    wire [31:0] res = (e_jal || e_jalr) ? e_pc + 32'd4 : alu_res;

    assign dmem_read_ready   = e_v && e_ld;
    assign dmem_read_address = addr;
    wire [31:0] sdata; wire [3:0] sstrb;
    stf u_stf (.d(b), .f3(e_f3), .a(addr[1:0]), .data(sdata), .strb(sstrb));

    always @(posedge clk or negedge reset)
        if (!reset) begin w_v <= 1'b0; exception <= 1'b0; end
        else begin
            w_v <= e_v;
            w_wr <= e_wr;  w_ld <= e_ld;  w_st <= e_st;  w_rd <= e_rd;  w_f3 <= e_f3;
            w_res <= res;  w_addr <= addr; w_sdata <= sdata; w_strb <= sstrb;
            exception <= e_v && e_ill;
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

    wire        rfw_en  = w_v && w_wr;
    wire [ 4:0] rfw_rd  = w_rd;
    wire [31:0] rfw_val = wb_val;
endmodule
