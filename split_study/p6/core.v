`timescale 1ns/1ps
// p6 = p5 with EX split in two (step 3 of the split study).
// p5's longest stage was EX: it computed a result and used it in the same
// cycle (forward -> address add -> data memory, 7.32 ns; forward -> compare
// -> branch -> flush/PC, 7.25 ns). Now EX1 computes, EX2 acts:
//
//   IF/ID : PC -> instruction memory, decode
//   RR    : register-file read, bypass from EX2 / MEM (non-load) and WB
//   EX1   : forwarding from EX2 / WB, ALU, compare, address, target
//   EX2   : branch redirect from registers, data-memory address, store format (new)
//   MEM   : load data arrives, alignment; store written to memory
//   WB    : register-file write
//
// Cost: branch penalty 4 (was 3), load-use up to 2 cycles (was 1).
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
    wire        lu;
    wire        hold = lu && !redirect;

    // ======================= IF/ID =========================================
    reg  [31:0] pc_f;
    reg         f_v;
    reg  [31:0] f_pc;
    assign inst_mem_address = hold ? f_pc : pc_f;
    assign pc_out = pc_f;
    always @(posedge clk or negedge reset)
        if (!reset) begin pc_f <= RESET; f_v <= 1'b0; f_pc <= 32'h0; end
        else if (!hold) begin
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

    reg         x_v, x_lui, x_auipc, x_jal, x_jalr, x_br, x_ld, x_st, x_opi, x_sub, x_sra, x_wr, x_ill, x_use1, x_use2;
    reg  [ 4:0] x_rs1, x_rs2, x_rd;
    reg  [ 2:0] x_f3, x_af3;
    reg  [31:0] x_imm, x_pc;
    always @(posedge clk or negedge reset)
        if (!reset) x_v <= 1'b0;
        else if (redirect) x_v <= 1'b0;
        else if (!hold) begin
            x_v <= f_v;
            x_pc <= f_pc;   x_imm <= d_imm;  x_rs1 <= d_rs1; x_rs2 <= d_rs2; x_rd <= d_rd;
            x_lui <= d_lui; x_auipc <= d_auipc; x_jal <= d_jal; x_jalr <= d_jalr;
            x_br <= d_br;   x_ld <= d_ld;    x_st <= d_st;   x_opi <= d_opi;
            x_f3 <= d_f3;   x_af3 <= d_af3;  x_sub <= d_sub; x_sra <= d_sra;
            x_wr <= d_wr;   x_ill <= d_ill;  x_use1 <= d_use1; x_use2 <= d_use2;
        end

    // ======================= RR ============================================
    reg  [31:0] regs [1:31];
    reg         e_v, e_jal, e_jalr, e_br, e_ld, e_st, e_sub, e_sra, e_wr, e_ill;
    reg  [ 1:0] e_f1, e_f2;               // {from WB, from EX2}
    reg  [ 4:0] e_rd;
    reg  [ 2:0] e_f3, e_af3;
    reg  [31:0] e_a, e_b, e_imm, e_pc;
    reg         y_v, y_wr, y_ld, y_st, y_taken, y_ill;
    reg  [ 4:0] y_rd;
    reg  [ 2:0] y_f3;
    reg  [31:0] y_res, y_addr, y_tgt, y_sdat;
    reg         m_v, m_wr, m_ld, m_st;
    reg  [ 4:0] m_rd;
    reg  [ 2:0] m_f3;
    reg  [31:0] m_res, m_addr, m_sdata;
    reg  [ 3:0] m_strb;
    reg         w_v, w_wr;
    reg  [ 4:0] w_rd;
    reg  [31:0] w_val;

    // older instructions: EX1 (1 ahead), EX2 (2), MEM (3), WB (4)
    wire he1 = e_v && e_wr && e_rd == x_rs1;
    wire he2 = e_v && e_wr && e_rd == x_rs2;
    wire hy1 = y_v && y_wr && y_rd == x_rs1;
    wire hy2 = y_v && y_wr && y_rd == x_rs2;
    wire hm1 = m_v && m_wr && m_rd == x_rs1;
    wire hm2 = m_v && m_wr && m_rd == x_rs2;
    wire hw1 = w_v && w_wr && w_rd == x_rs1;
    wire hw2 = w_v && w_wr && w_rd == x_rs2;
    // bypass now (newest first): EX2 > MEM (non-load) > WB > register file
    wire [31:0] rv1 = (x_rs1 == 5'd0) ? 32'h0 : hy1 ? y_res : (hm1 && !m_ld) ? m_res :
                      hw1 ? w_val : regs[x_rs1];
    wire [31:0] rv2 = (x_rs2 == 5'd0) ? 32'h0 : hy2 ? y_res : (hm2 && !m_ld) ? m_res :
                      hw2 ? w_val : regs[x_rs2];
    // forward later in EX1: from EX2 (instruction now in EX1) or from WB (load now in MEM)
    wire [1:0] f1 = !x_use1 ? 2'b00 : he1 ? 2'b01 : (!hy1 && hm1 && m_ld) ? 2'b10 : 2'b00;
    wire [1:0] f2 = !x_use2 ? 2'b00 : he2 ? 2'b01 : (!hy2 && hm2 && m_ld) ? 2'b10 : 2'b00;
    // load-use: a load in EX1 or EX2 has no data in time
    assign lu = x_v && ((e_v && e_ld && ((x_use1 && he1) || (x_use2 && he2))) ||
                        (y_v && y_ld && ((x_use1 && hy1) || (x_use2 && hy2))));

    always @(posedge clk or negedge reset)
        if (!reset) e_v <= 1'b0;
        else begin
            e_v   <= x_v && !redirect && !lu;
            e_a   <= x_lui ? 32'h0 : x_auipc ? x_pc : rv1;
            e_b   <= (x_opi || x_lui || x_auipc) ? x_imm : rv2;
            e_f1  <= f1;     e_f2 <= f2;
            e_imm <= x_imm;  e_pc <= x_pc;  e_rd <= x_rd;
            e_jal <= x_jal;  e_jalr <= x_jalr; e_br <= x_br; e_ld <= x_ld; e_st <= x_st;
            e_f3  <= x_f3;   e_af3 <= x_af3; e_sub <= x_sub; e_sra <= x_sra;
            e_wr  <= x_wr;   e_ill <= x_ill;
        end

    // ======================= EX1 ===========================================
    wire [31:0] a = e_f1[0] ? y_res : e_f1[1] ? w_val : e_a;
    wire [31:0] b = e_f2[0] ? y_res : e_f2[1] ? w_val : e_b;
    wire [31:0] alu_res;
    wire        cond;
    alu u_alu (.a(a), .b(b), .af3(e_af3), .sub(e_sub), .sra(e_sra), .bf3(e_f3),
               .res(alu_res), .cond(cond));
    wire [31:0] addr  = a + e_imm;
    wire [31:0] etgt  = e_jalr ? {addr[31:1], 1'b0} : e_pc + e_imm;
    wire        taken = e_jal || e_jalr || (e_br && cond);
    wire [31:0] res   = (e_jal || e_jalr) ? e_pc + 32'd4 : alu_res;

    always @(posedge clk or negedge reset)
        if (!reset) y_v <= 1'b0;
        else begin
            y_v <= e_v && !redirect;
            y_wr <= e_wr;  y_ld <= e_ld;  y_st <= e_st;  y_rd <= e_rd;  y_f3 <= e_f3;
            y_res <= res;  y_addr <= addr; y_tgt <= etgt; y_taken <= taken; y_sdat <= b;
            y_ill <= e_ill;
        end

    // ======================= EX2 ===========================================
    assign redirect = y_v && y_taken;
    assign tgt      = y_tgt;
    assign dmem_read_ready   = y_v && y_ld;
    assign dmem_read_address = y_addr;
    wire [31:0] sdata; wire [3:0] sstrb;
    stf u_stf (.d(y_sdat), .f3(y_f3), .a(y_addr[1:0]), .data(sdata), .strb(sstrb));

    always @(posedge clk or negedge reset)
        if (!reset) begin m_v <= 1'b0; exception <= 1'b0; end
        else begin
            m_v <= y_v;
            m_wr <= y_wr;  m_ld <= y_ld;  m_st <= y_st;  m_rd <= y_rd;  m_f3 <= y_f3;
            m_res <= y_res; m_addr <= y_addr; m_sdata <= sdata; m_strb <= sstrb;
            exception <= y_v && y_ill;
        end

    // ======================= MEM ===========================================
    wire [31:0] ldv;
    ldal u_ldal (.w(dmem_read_data_temp), .f3(m_f3), .a(m_addr[1:0]), .v(ldv));
    assign dmem_write_ready   = m_v && m_st;
    assign dmem_write_address = m_addr;
    assign dmem_write_data    = m_sdata;
    assign dmem_write_byte    = m_strb;

    always @(posedge clk or negedge reset)
        if (!reset) w_v <= 1'b0;
        else begin
            w_v <= m_v;  w_wr <= m_wr;  w_rd <= m_rd;
            w_val <= m_ld ? ldv : m_res;
        end

    // ======================= WB ============================================
    integer k;
    always @(posedge clk or negedge reset)
        if (!reset) for (k = 1; k < 32; k = k + 1) regs[k] <= 32'h0;
        else if (w_v && w_wr) regs[w_rd] <= w_val;

    wire        rfw_en  = w_v && w_wr;
    wire [ 4:0] rfw_rd  = w_rd;
    wire [31:0] rfw_val = w_val;
endmodule
