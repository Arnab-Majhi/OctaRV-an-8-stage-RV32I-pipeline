`timescale 1ns/1ps
// tb_id_stage: decode and immediate generation of id_stage on its own.
// All 37 RV32I instructions + fence + an illegal word are encoded here from
// their fields; the expected immediate is the value given to the encoder (not
// re-extracted from the instruction bits), so the test does not repeat the
// design's own slicing. Checks: rd, writes-rd (x0 and illegal dropped),
// kind flags, ALU function, sub/sra, illegal flag, immediate, ALU operands,
// PC + 4 and PC + imm.
module tb_id_stage;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_p = 1;

    reg  [31:0] if2_pc = 32'h100, if2_instr = 32'h13;
    reg         if2_v = 0;
    wire        id_v, id_pt, id_ph, lu_hazard;
    wire [31:0] id_pc, id_instr, id_ptgt, d_imm, d_pc4, d_pcimm, d_op1, d_op2;
    wire [ 1:0] id_pctr, d_f1, d_f2;
    wire [ 4:0] d_rd;
    wire        d_wr, d_ld, d_st, d_br, d_jal, d_jalr, d_sub, d_sra, d_ill;
    wire [ 2:0] d_alu_f3;

    id_stage dut (
        .clk(clk), .rst_p(rst_p), .gstall(1'b0), .redirect(1'b0),
        .if2_v(if2_v), .if2_pc(if2_pc), .if2_instr(if2_instr), .if2_pt(1'b0), .if2_ptgt(32'h0),
        .if2_ph(1'b0), .if2_pctr(2'b00),
        .rf_we(1'b0), .rf_waddr(5'd0), .rf_wdata(32'h0),
        .ex1_v(1'b0), .ex1_wr(1'b0), .ex1_rd(5'd0), .ex1_ld(1'b0),
        .ex2_v(1'b0), .ex2_wr(1'b0), .ex2_rd(5'd0), .ex2_ld(1'b0), .ex2_res(32'h0),
        .m1_v(1'b0),  .m1_wr(1'b0),  .m1_rd(5'd0),  .m1_ld(1'b0),  .m1_res(32'h0),
        .m2_v(1'b0),  .m2_wr(1'b0),  .m2_rd(5'd0),  .m2_ld(1'b0),  .m2_res(32'h0),
        .wb_v(1'b0),  .wb_wr(1'b0),  .wb_rd(5'd0),                 .wb_val(32'h0),
        .id_v(id_v), .id_pc(id_pc), .id_instr(id_instr), .id_pt(id_pt), .id_ptgt(id_ptgt),
        .id_ph(id_ph), .id_pctr(id_pctr),
        .lu_hazard(lu_hazard), .d_imm(d_imm), .d_pc4(d_pc4), .d_pcimm(d_pcimm),
        .d_op1(d_op1), .d_op2(d_op2), .d_f1(d_f1), .d_f2(d_f2), .d_rd(d_rd), .d_wr(d_wr),
        .d_ld(d_ld), .d_st(d_st), .d_br(d_br), .d_jal(d_jal), .d_jalr(d_jalr),
        .d_sub(d_sub), .d_sra(d_sra), .d_alu_f3(d_alu_f3), .d_ill(d_ill));

    // ---- encoders (RISC-V base formats) ---------------------------------------
    function [31:0] R(input [6:0] f7, input [4:0] rs2, rs1, input [2:0] f3, input [4:0] rd, input [6:0] op);
        R = {f7, rs2, rs1, f3, rd, op};
    endfunction
    function [31:0] I(input [11:0] imm, input [4:0] rs1, input [2:0] f3, input [4:0] rd, input [6:0] op);
        I = {imm, rs1, f3, rd, op};
    endfunction
    function [31:0] S(input [11:0] imm, input [4:0] rs2, rs1, input [2:0] f3, input [6:0] op);
        S = {imm[11:5], rs2, rs1, f3, imm[4:0], op};
    endfunction
    function [31:0] B(input [12:0] imm, input [4:0] rs2, rs1, input [2:0] f3);
        B = {imm[12], imm[10:5], rs2, rs1, f3, imm[4:1], imm[11], 7'b1100011};
    endfunction
    function [31:0] U(input [19:0] imm, input [4:0] rd, input [6:0] op);
        U = {imm, rd, op};
    endfunction
    function [31:0] J(input [20:0] imm, input [4:0] rd);
        J = {imm[20], imm[10:1], imm[11], imm[19:12], rd, 7'b1101111};
    endfunction

    localparam [6:0] LUI = 7'b0110111, AUIPC = 7'b0010111, JALR = 7'b1100111, LOAD = 7'b0000011,
                     STORE = 7'b0100011, OPI = 7'b0010011, OP = 7'b0110011, FENCE = 7'b0001111;
    // kind codes for the expected flags
    localparam K_ALU = 0, K_LD = 1, K_ST = 2, K_BR = 3, K_JAL = 4, K_JALR = 5, K_UPPER = 6, K_FENCE = 7, K_ILL = 8;

    integer errors = 0, n = 0;

    // one instruction: drive it into IF2, clock it into ID, check the decode
    task chk(input [8*8-1:0] name, input [31:0] instr, input integer kind, input [31:0] e_imm,
             input use_imm, input [2:0] e_f3, input e_sub, input e_sra);
        reg e_wr; reg [4:0] e_rd;
        begin
            @(negedge clk); if2_v = 1; if2_instr = instr;
            @(negedge clk);
            n = n + 1;
            e_rd = instr[11:7];
            e_wr = (kind == K_ALU || kind == K_LD || kind == K_JAL || kind == K_JALR || kind == K_UPPER) && e_rd != 0;
            if (d_rd !== e_rd || d_wr !== e_wr || d_ld !== (kind == K_LD) || d_st !== (kind == K_ST) ||
                d_br !== (kind == K_BR) || d_jal !== (kind == K_JAL) || d_jalr !== (kind == K_JALR) ||
                d_ill !== (kind == K_ILL) ||
                // funct3 means nothing for jal (bits 14:12 are offset bits; its result is PC + 4)
                (kind != K_ILL && kind != K_JAL && kind != K_FENCE && d_alu_f3 !== e_f3) ||
                d_sub !== e_sub || d_sra !== e_sra || (use_imm && d_imm !== e_imm) ||
                d_pc4 !== if2_pc + 4 || (use_imm && d_pcimm !== if2_pc + e_imm)) begin
                errors = errors + 1;
                $display("ERROR %0s %h: rd=%0d wr=%b ld=%b st=%b br=%b jal=%b jalr=%b ill=%b f3=%b sub=%b sra=%b imm=%h (expected imm %h)",
                         name, instr, d_rd, d_wr, d_ld, d_st, d_br, d_jal, d_jalr, d_ill, d_alu_f3, d_sub, d_sra, d_imm, e_imm);
            end
            // ALU operands prepared in ID
            if (instr[6:0] == LUI   && (d_op1 !== 32'h0  || d_op2 !== e_imm)) begin errors = errors + 1; $display("ERROR %0s operands", name); end
            if (instr[6:0] == AUIPC && (d_op1 !== if2_pc || d_op2 !== e_imm)) begin errors = errors + 1; $display("ERROR %0s operands", name); end
            if (instr[6:0] == OPI   && d_op2 !== e_imm)                       begin errors = errors + 1; $display("ERROR %0s operand 2", name); end
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_p = 0;
        //    name      instruction                                        kind     expected imm   imm? f3      sub sra
        chk("lui",    U(20'hABCDE, 5, LUI),                                K_UPPER, 32'hABCDE000, 1, 3'b000, 0, 0);
        chk("auipc",  U(20'h80001, 6, AUIPC),                              K_UPPER, 32'h80001000, 1, 3'b000, 0, 0);
        chk("jal+",   J(21'h0007FE, 1),                                    K_JAL,   32'h000007FE, 1, 3'b000, 0, 0);
        chk("jal-",   J(21'h1FFFFC, 1),                                    K_JAL,   32'hFFFFFFFC, 1, 3'b000, 0, 0);
        chk("jal x0", J(21'h000010, 0),                                    K_JAL,   32'h00000010, 1, 3'b000, 0, 0);
        chk("jalr",   I(12'hFFC, 2, 3'b000, 1, JALR),                      K_JALR,  32'hFFFFFFFC, 1, 3'b000, 0, 0);
        chk("beq",    B(13'h1FF8, 4, 3, 3'b000),                           K_BR,    32'hFFFFFFF8, 1, 3'b000, 0, 0);
        chk("bne",    B(13'h0FFE, 4, 3, 3'b001),                           K_BR,    32'h00000FFE, 1, 3'b001, 0, 0);
        chk("blt",    B(13'h1000, 4, 3, 3'b100),                           K_BR,    32'hFFFFF000, 1, 3'b100, 0, 0);
        chk("bge",    B(13'h0004, 4, 3, 3'b101),                           K_BR,    32'h00000004, 1, 3'b101, 0, 0);
        chk("bltu",   B(13'h0802, 4, 3, 3'b110),                           K_BR,    32'h00000802, 1, 3'b110, 0, 0);
        chk("bgeu",   B(13'h1FFE, 4, 3, 3'b111),                           K_BR,    32'hFFFFFFFE, 1, 3'b111, 0, 0);
        chk("lb",     I(12'hFFF, 8, 3'b000, 7, LOAD),                      K_LD,    32'hFFFFFFFF, 1, 3'b000, 0, 0);
        chk("lh",     I(12'h7FF, 8, 3'b001, 7, LOAD),                      K_LD,    32'h000007FF, 1, 3'b001, 0, 0);
        chk("lw",     I(12'h800, 8, 3'b010, 7, LOAD),                      K_LD,    32'hFFFFF800, 1, 3'b010, 0, 0);
        chk("lbu",    I(12'h001, 8, 3'b100, 7, LOAD),                      K_LD,    32'h00000001, 1, 3'b100, 0, 0);
        chk("lhu",    I(12'h002, 8, 3'b101, 7, LOAD),                      K_LD,    32'h00000002, 1, 3'b101, 0, 0);
        chk("sb",     S(12'h800, 9, 8, 3'b000, STORE),                     K_ST,    32'hFFFFF800, 1, 3'b000, 0, 0);
        chk("sh",     S(12'h005, 9, 8, 3'b001, STORE),                     K_ST,    32'h00000005, 1, 3'b001, 0, 0);
        chk("sw",     S(12'hFE1, 9, 8, 3'b010, STORE),                     K_ST,    32'hFFFFFFE1, 1, 3'b010, 0, 0);
        chk("addi",   I(12'hC00, 1, 3'b000, 10, OPI),                      K_ALU,   32'hFFFFFC00, 1, 3'b000, 0, 0);
        chk("slti",   I(12'h7FF, 1, 3'b010, 10, OPI),                      K_ALU,   32'h000007FF, 1, 3'b010, 0, 0);
        chk("sltiu",  I(12'hFFF, 1, 3'b011, 10, OPI),                      K_ALU,   32'hFFFFFFFF, 1, 3'b011, 0, 0);
        chk("xori",   I(12'h555, 1, 3'b100, 10, OPI),                      K_ALU,   32'h00000555, 1, 3'b100, 0, 0);
        chk("ori",    I(12'hAAA, 1, 3'b110, 10, OPI),                      K_ALU,   32'hFFFFFAAA, 1, 3'b110, 0, 0);
        chk("andi",   I(12'h0F0, 1, 3'b111, 10, OPI),                      K_ALU,   32'h000000F0, 1, 3'b111, 0, 0);
        chk("slli",   I(12'h01F, 1, 3'b001, 10, OPI),                      K_ALU,   32'h0000001F, 1, 3'b001, 0, 0);
        chk("srli",   I(12'h01F, 1, 3'b101, 10, OPI),                      K_ALU,   32'h0000001F, 1, 3'b101, 0, 0);
        chk("srai",   I(12'h41F, 1, 3'b101, 10, OPI),                      K_ALU,   32'h0000041F, 1, 3'b101, 0, 1);
        chk("add",    R(7'h00, 2, 1, 3'b000, 11, OP),                      K_ALU,   32'h0,         0, 3'b000, 0, 0);
        chk("sub",    R(7'h20, 2, 1, 3'b000, 11, OP),                      K_ALU,   32'h0,         0, 3'b000, 1, 0);
        chk("sll",    R(7'h00, 2, 1, 3'b001, 11, OP),                      K_ALU,   32'h0,         0, 3'b001, 0, 0);
        chk("slt",    R(7'h00, 2, 1, 3'b010, 11, OP),                      K_ALU,   32'h0,         0, 3'b010, 0, 0);
        chk("sltu",   R(7'h00, 2, 1, 3'b011, 11, OP),                      K_ALU,   32'h0,         0, 3'b011, 0, 0);
        chk("xor",    R(7'h00, 2, 1, 3'b100, 11, OP),                      K_ALU,   32'h0,         0, 3'b100, 0, 0);
        chk("srl",    R(7'h00, 2, 1, 3'b101, 11, OP),                      K_ALU,   32'h0,         0, 3'b101, 0, 0);
        chk("sra",    R(7'h20, 2, 1, 3'b101, 11, OP),                      K_ALU,   32'h0,         0, 3'b101, 0, 1);
        chk("or",     R(7'h00, 2, 1, 3'b110, 11, OP),                      K_ALU,   32'h0,         0, 3'b110, 0, 0);
        chk("and",    R(7'h00, 2, 1, 3'b111, 11, OP),                      K_ALU,   32'h0,         0, 3'b111, 0, 0);
        chk("addi x0",I(12'h005, 1, 3'b000, 0, OPI),                       K_ALU,   32'h00000005, 1, 3'b000, 0, 0);
        chk("fence",  I(12'h0FF, 0, 3'b000, 0, FENCE),                     K_FENCE, 32'h0,         0, 3'b000, 0, 0);
        chk("illegal",32'hFFFFFFFF,                                        K_ILL,   32'h0,         0, 3'b000, 0, 0);

        if (errors == 0) $display("PASS tb_id_stage (%0d instructions)", n);
        else             $display("FAIL tb_id_stage errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_id_stage timeout"); $finish; end
endmodule
