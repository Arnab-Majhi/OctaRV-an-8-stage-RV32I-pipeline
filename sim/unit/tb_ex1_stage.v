`timescale 1ns/1ps
// tb_ex1_stage: ALU, branch compare, address/target and forwarding of ex1_stage
// on its own. Every ALU operation and every branch type is run on all pairs of
// edge-case operands. The reference is written differently from the design
// (arithmetic shift by 64-bit sign extension, signed compare from sign bits),
// so a shared mistake is unlikely. Also: JAL/JALR result and target (JALR clears
// bit 0), load/store address, store data, and the two EX1 forwarding sources.
module tb_ex1_stage;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_p = 1;

    reg         id_v = 0;
    reg  [31:0] id_pc = 32'h200, d_imm = 0, d_pc4 = 0, d_pcimm = 0, d_op1 = 0, d_op2 = 0;
    reg  [ 1:0] d_f1 = 0, d_f2 = 0;
    reg  [ 2:0] d_alu_f3 = 0;
    reg         d_ld = 0, d_st = 0, d_br = 0, d_jal = 0, d_jalr = 0, d_sub = 0, d_sra = 0;
    reg  [31:0] ex2_res = 0, wb_val = 0;

    wire        ex1_v, ex1_wr, ex1_ld, ex1_st, ex1_br, ex1_ill, ex1_pt, ex1_ph, ex1_taken, ex1_jmp;
    wire [31:0] ex1_pc, ex1_pc4, ex1_instr, ex1_ptgt, ex1_res, ex1_addr, ex1_tgt, ex1_sdat;
    wire [ 1:0] ex1_f1, ex1_f2, ex1_pctr;
    wire [ 4:0] ex1_rd;
    wire [ 2:0] ex1_f3;

    ex1_stage dut (
        .clk(clk), .rst_p(rst_p), .gstall(1'b0), .redirect(1'b0), .lu_hazard(1'b0),
        .id_v(id_v), .id_pc(id_pc), .id_instr(32'h13), .id_pt(1'b0), .id_ptgt(32'h0), .id_ph(1'b0), .id_pctr(2'b00),
        .d_imm(d_imm), .d_pc4(d_pc4), .d_pcimm(d_pcimm), .d_op1(d_op1), .d_op2(d_op2),
        .d_f1(d_f1), .d_f2(d_f2), .d_rd(5'd3), .d_wr(1'b1), .d_ld(d_ld), .d_st(d_st), .d_br(d_br),
        .d_jal(d_jal), .d_jalr(d_jalr), .d_sub(d_sub), .d_sra(d_sra), .d_alu_f3(d_alu_f3), .d_ill(1'b0),
        .ex2_res(ex2_res), .wb_val(wb_val),
        .ex1_v(ex1_v), .ex1_pc(ex1_pc), .ex1_pc4(ex1_pc4), .ex1_instr(ex1_instr), .ex1_f1(ex1_f1), .ex1_f2(ex1_f2),
        .ex1_rd(ex1_rd), .ex1_wr(ex1_wr), .ex1_ld(ex1_ld), .ex1_st(ex1_st), .ex1_br(ex1_br), .ex1_f3(ex1_f3),
        .ex1_ill(ex1_ill), .ex1_pt(ex1_pt), .ex1_ptgt(ex1_ptgt), .ex1_ph(ex1_ph), .ex1_pctr(ex1_pctr),
        .ex1_res(ex1_res), .ex1_addr(ex1_addr), .ex1_tgt(ex1_tgt), .ex1_taken(ex1_taken),
        .ex1_jmp(ex1_jmp), .ex1_sdat(ex1_sdat));

    reg [31:0] V [0:9];                  // edge-case operands
    integer errors = 0, n = 0, i, j, op;

    // ---- reference -------------------------------------------------------------
    function lt_signed(input [31:0] a, b);
        lt_signed = (a[31] != b[31]) ? a[31] : (a < b);
    endfunction
    function [31:0] alu_ref(input integer op, input [31:0] a, b);
        reg [63:0] ext;
        begin
            case (op)
                0: alu_ref = a + b;                                   // add
                1: alu_ref = a - b;                                   // sub
                2: alu_ref = a << b[4:0];                             // sll
                3: alu_ref = {31'b0, lt_signed(a, b)};                // slt
                4: alu_ref = {31'b0, a < b};                          // sltu
                5: alu_ref = a ^ b;                                   // xor
                6: alu_ref = a >> b[4:0];                             // srl
                7: begin ext = {{32{a[31]}}, a} >> b[4:0]; alu_ref = ext[31:0]; end   // sra
                8: alu_ref = a | b;                                   // or
                default: alu_ref = a & b;                             // and
            endcase
        end
    endfunction
    // op -> {funct3, sub, sra}
    function [4:0] ctl(input integer op);
        case (op)
            0: ctl = {3'b000, 1'b0, 1'b0};  1: ctl = {3'b000, 1'b1, 1'b0};
            2: ctl = {3'b001, 2'b00};       3: ctl = {3'b010, 2'b00};
            4: ctl = {3'b011, 2'b00};       5: ctl = {3'b100, 2'b00};
            6: ctl = {3'b101, 2'b00};       7: ctl = {3'b101, 1'b0, 1'b1};
            8: ctl = {3'b110, 2'b00};       default: ctl = {3'b111, 2'b00};
        endcase
    endfunction
    function br_ref(input [2:0] f3, input [31:0] a, b);
        case (f3)
            3'b000: br_ref = (a == b);           3'b001: br_ref = (a != b);
            3'b100: br_ref = lt_signed(a, b);    3'b101: br_ref = !lt_signed(a, b);
            3'b110: br_ref = (a < b);            default: br_ref = !(a < b);
        endcase
    endfunction

    task clear_kind; begin d_ld = 0; d_st = 0; d_br = 0; d_jal = 0; d_jalr = 0; d_sub = 0; d_sra = 0; d_f1 = 0; d_f2 = 0; end endtask
    task step; begin @(negedge clk); id_v = 1; @(negedge clk); n = n + 1; end endtask
    task err(input [8*24-1:0] what, input [31:0] a, b, got, exp);
        begin errors = errors + 1; if (errors < 20) $display("ERROR %0s a=%h b=%h got=%h expected=%h", what, a, b, got, exp); end
    endtask

    reg [2:0] f3s [0:5];
    initial begin
        V[0] = 32'h0; V[1] = 32'h1; V[2] = 32'hFFFFFFFF; V[3] = 32'h80000000; V[4] = 32'h7FFFFFFF;
        V[5] = 32'd31; V[6] = 32'd32; V[7] = 32'd33; V[8] = 32'h12345678; V[9] = 32'hFFFF0000;
        f3s[0] = 3'b000; f3s[1] = 3'b001; f3s[2] = 3'b100; f3s[3] = 3'b101; f3s[4] = 3'b110; f3s[5] = 3'b111;
        repeat (2) @(negedge clk);
        rst_p = 0;

        // ---- ALU: 10 operations x 10 x 10 operand pairs -------------------------
        for (op = 0; op < 10; op = op + 1)
            for (i = 0; i < 10; i = i + 1)
                for (j = 0; j < 10; j = j + 1) begin
                    clear_kind; {d_alu_f3, d_sub, d_sra} = ctl(op);
                    d_op1 = V[i]; d_op2 = V[j]; d_imm = 32'h10;
                    step;
                    if (ex1_res !== alu_ref(op, V[i], V[j])) err("ALU", V[i], V[j], ex1_res, alu_ref(op, V[i], V[j]));
                    if (ex1_addr !== V[i] + 32'h10)          err("address", V[i], 32'h10, ex1_addr, V[i] + 32'h10);
                    if (ex1_sdat !== V[j])                    err("store data", V[i], V[j], ex1_sdat, V[j]);
                    if (ex1_taken !== 1'b0)                   err("ALU op taken", V[i], V[j], ex1_taken, 0);
                end

        // ---- branches: 6 types x 10 x 10 -------------------------------------------
        for (op = 0; op < 6; op = op + 1)
            for (i = 0; i < 10; i = i + 1)
                for (j = 0; j < 10; j = j + 1) begin
                    clear_kind; d_br = 1; d_alu_f3 = f3s[op];
                    d_op1 = V[i]; d_op2 = V[j]; d_pcimm = 32'h1F0; d_pc4 = 32'h204;
                    step;
                    if (ex1_taken !== br_ref(f3s[op], V[i], V[j])) err("branch", V[i], V[j], ex1_taken, br_ref(f3s[op], V[i], V[j]));
                    if (ex1_tgt !== 32'h1F0) err("branch target", V[i], V[j], ex1_tgt, 32'h1F0);
                end

        // ---- JAL / JALR --------------------------------------------------------------
        clear_kind; d_jal = 1; d_pc4 = 32'h204; d_pcimm = 32'h400; d_op1 = 32'hDEAD; step;
        if (ex1_res !== 32'h204 || ex1_tgt !== 32'h400 || !ex1_taken || !ex1_jmp) err("jal", 0, 0, ex1_res, 32'h204);
        clear_kind; d_jalr = 1; d_pc4 = 32'h204; d_op1 = 32'h1001; d_imm = 32'h4; step;
        if (ex1_res !== 32'h204 || ex1_tgt !== 32'h1004 || !ex1_taken || !ex1_jmp) err("jalr (clears bit 0)", 32'h1001, 4, ex1_tgt, 32'h1004);
        clear_kind; d_jalr = 1; d_op1 = 32'h1000; d_imm = 32'hFFFFFFFF; step;
        if (ex1_tgt !== 32'h0FFE) err("jalr negative offset", 32'h1000, 32'hFFFFFFFF, ex1_tgt, 32'h0FFE);

        // ---- forwarding: f=01 takes ex2_res, f=10 takes wb_val ---------------------------
        clear_kind; d_alu_f3 = 3'b000; d_op1 = 32'h1; d_op2 = 32'h2; ex2_res = 32'h100; wb_val = 32'h2000;
        d_f1 = 2'b01; d_f2 = 2'b10; step;
        if (ex1_res !== 32'h2100) err("forward EX2 + WB", 32'h100, 32'h2000, ex1_res, 32'h2100);
        clear_kind; d_op1 = 32'h1; d_op2 = 32'h2; d_f1 = 2'b10; d_f2 = 2'b01; step;
        if (ex1_res !== 32'h2100) err("forward WB + EX2", 32'h2000, 32'h100, ex1_res, 32'h2100);
        clear_kind; d_op1 = 32'h1; d_op2 = 32'h2; step;
        if (ex1_res !== 32'h3) err("no forwarding", 1, 2, ex1_res, 3);

        if (errors == 0) $display("PASS tb_ex1_stage (%0d cases)", n);
        else             $display("FAIL tb_ex1_stage errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_ex1_stage timeout"); $finish; end
endmodule
