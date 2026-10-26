`timescale 1ns/1ps
// tb_id_hazard: the hazard logic of id_stage, driven directly (no pipeline).
// The instruction in ID is "add x3, x5, x6" (or "addi x3, x5, 6"); the older
// instructions in EX1, EX2, MEM1, MEM2, WB are set through the hazard inputs.
// Checks for every source stage: the bypassed operand value (d_op1/d_op2), the
// EX1 forward select (d_f1/d_f2: 01 = from EX2, 10 = from WB), the load-use
// stall, the priority when several stages write the same register (newest
// wins), that invalid or non-writing stages are ignored, that the rs2 bits of
// an immediate instruction never cause a hazard, and that a bubble in ID never stalls.
module tb_id_hazard;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_p = 1;

    reg  [31:0] if2_instr = 32'h13;
    reg         if2_v = 0;
    reg         rf_we = 0;  reg [4:0] rf_waddr = 0;  reg [31:0] rf_wdata = 0;
    reg         ex1_v = 0, ex1_wr = 0, ex1_ld = 0;  reg [4:0] ex1_rd = 0;
    reg         ex2_v = 0, ex2_wr = 0, ex2_ld = 0;  reg [4:0] ex2_rd = 0;  reg [31:0] ex2_res = 32'hE2E2E2E2;
    reg         m1_v  = 0, m1_wr  = 0, m1_ld  = 0;  reg [4:0] m1_rd  = 0;  reg [31:0] m1_res  = 32'h31313131;
    reg         m2_v  = 0, m2_wr  = 0, m2_ld  = 0;  reg [4:0] m2_rd  = 0;  reg [31:0] m2_res  = 32'h32323232;
    reg         wb_v  = 0, wb_wr  = 0;              reg [4:0] wb_rd  = 0;  reg [31:0] wb_val  = 32'hB0B0B0B0;

    wire        id_v, id_pt, id_ph, lu_hazard, d_wr, d_ld, d_st, d_br, d_jal, d_jalr, d_sub, d_sra, d_ill;
    wire [31:0] id_pc, id_instr, id_ptgt, d_imm, d_pc4, d_pcimm, d_op1, d_op2;
    wire [ 1:0] id_pctr, d_f1, d_f2;
    wire [ 4:0] d_rd;
    wire [ 2:0] d_alu_f3;

    id_stage dut (
        .clk(clk), .rst_p(rst_p), .gstall(1'b0), .redirect(1'b0),
        .if2_v(if2_v), .if2_pc(32'h100), .if2_instr(if2_instr), .if2_pt(1'b0), .if2_ptgt(32'h0),
        .if2_ph(1'b0), .if2_pctr(2'b00),
        .rf_we(rf_we), .rf_waddr(rf_waddr), .rf_wdata(rf_wdata),
        .ex1_v(ex1_v), .ex1_wr(ex1_wr), .ex1_rd(ex1_rd), .ex1_ld(ex1_ld),
        .ex2_v(ex2_v), .ex2_wr(ex2_wr), .ex2_rd(ex2_rd), .ex2_ld(ex2_ld), .ex2_res(ex2_res),
        .m1_v(m1_v),   .m1_wr(m1_wr),   .m1_rd(m1_rd),   .m1_ld(m1_ld),   .m1_res(m1_res),
        .m2_v(m2_v),   .m2_wr(m2_wr),   .m2_rd(m2_rd),   .m2_ld(m2_ld),   .m2_res(m2_res),
        .wb_v(wb_v),   .wb_wr(wb_wr),   .wb_rd(wb_rd),                    .wb_val(wb_val),
        .id_v(id_v), .id_pc(id_pc), .id_instr(id_instr), .id_pt(id_pt), .id_ptgt(id_ptgt),
        .id_ph(id_ph), .id_pctr(id_pctr),
        .lu_hazard(lu_hazard), .d_imm(d_imm), .d_pc4(d_pc4), .d_pcimm(d_pcimm),
        .d_op1(d_op1), .d_op2(d_op2), .d_f1(d_f1), .d_f2(d_f2), .d_rd(d_rd), .d_wr(d_wr),
        .d_ld(d_ld), .d_st(d_st), .d_br(d_br), .d_jal(d_jal), .d_jalr(d_jalr),
        .d_sub(d_sub), .d_sra(d_sra), .d_alu_f3(d_alu_f3), .d_ill(d_ill));

    localparam [31:0] ADD_3_5_6  = {7'h00, 5'd6, 5'd5, 3'b000, 5'd3, 7'b0110011};   // add  x3, x5, x6
    localparam [31:0] ADDI_3_5_6 = {12'd6, 5'd5, 3'b000, 5'd3, 7'b0010011};         // addi x3, x5, 6 (rs2 field = 6)

    integer errors = 0, n = 0;

    task none;   // no older instruction writes anything
        begin {ex1_v, ex2_v, m1_v, m2_v, wb_v} = 0; {ex1_wr, ex2_wr, m1_wr, m2_wr, wb_wr} = 0;
              {ex1_ld, ex2_ld, m1_ld, m2_ld} = 0; {ex1_rd, ex2_rd, m1_rd, m2_rd, wb_rd} = 0; end
    endtask
    task load_id(input [31:0] instr, input v);
        begin @(negedge clk); if2_instr = instr; if2_v = v; none; @(negedge clk); end
    endtask
    task expect(input [8*44-1:0] what, input [31:0] e_op1, input [31:0] e_op2, input [1:0] e_f1, input [1:0] e_f2, input e_lu);
        begin
            #1; n = n + 1;
            if ((e_op1 !== 32'hx && d_op1 !== e_op1) || (e_op2 !== 32'hx && d_op2 !== e_op2) ||
                d_f1 !== e_f1 || d_f2 !== e_f2 || lu_hazard !== e_lu) begin
                errors = errors + 1;
                $display("ERROR %0s: op1=%h op2=%h f1=%b f2=%b lu=%b (expected %h %h %b %b %b)",
                         what, d_op1, d_op2, d_f1, d_f2, lu_hazard, e_op1, e_op2, e_f1, e_f2, e_lu);
            end
            none;
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_p = 0;
        // register file: x5 = 0x55, x6 = 0x66
        @(negedge clk); rf_we = 1; rf_waddr = 5; rf_wdata = 32'h55;
        @(negedge clk); rf_waddr = 6; rf_wdata = 32'h66;
        @(negedge clk); rf_we = 0;

        load_id(ADD_3_5_6, 1);
        expect("no older writer: register file",          32'h55, 32'h66, 2'b00, 2'b00, 0);

        // ---- rs1 from each stage ----------------------------------------------------
        wb_v = 1;  wb_wr = 1;  wb_rd = 5;                  expect("rs1 from WB (bypass)",   32'hB0B0B0B0, 32'h66, 2'b00, 2'b00, 0);
        m2_v = 1;  m2_wr = 1;  m2_rd = 5;                  expect("rs1 from MEM2 ALU",      32'h32323232, 32'h66, 2'b00, 2'b00, 0);
        m2_v = 1;  m2_wr = 1;  m2_rd = 5;  m2_ld = 1;      expect("rs1 = load in MEM2: f=10", 32'hx,      32'h66, 2'b10, 2'b00, 0);
        m1_v = 1;  m1_wr = 1;  m1_rd = 5;                  expect("rs1 from MEM1 ALU",      32'h31313131, 32'h66, 2'b00, 2'b00, 0);
        m1_v = 1;  m1_wr = 1;  m1_rd = 5;  m1_ld = 1;      expect("rs1 = load in MEM1: stall", 32'hx,     32'h66, 2'b00, 2'b00, 1);
        ex2_v = 1; ex2_wr = 1; ex2_rd = 5;                 expect("rs1 from EX2 ALU",       32'hE2E2E2E2, 32'h66, 2'b00, 2'b00, 0);
        ex2_v = 1; ex2_wr = 1; ex2_rd = 5; ex2_ld = 1;     expect("rs1 = load in EX2: stall", 32'hx,      32'h66, 2'b00, 2'b00, 1);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 5;                 expect("rs1 from EX1: f=01",     32'hx,        32'h66, 2'b01, 2'b00, 0);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 5; ex1_ld = 1;     expect("rs1 = load in EX1: stall", 32'hx,      32'h66, 2'b01, 2'b00, 1);

        // ---- rs2 -------------------------------------------------------------------------
        wb_v = 1;  wb_wr = 1;  wb_rd = 6;                  expect("rs2 from WB",            32'h55, 32'hB0B0B0B0, 2'b00, 2'b00, 0);
        ex2_v = 1; ex2_wr = 1; ex2_rd = 6;                 expect("rs2 from EX2",           32'h55, 32'hE2E2E2E2, 2'b00, 2'b00, 0);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 6;                 expect("rs2 from EX1: f2=01",    32'h55, 32'hx,        2'b00, 2'b01, 0);
        m2_v = 1;  m2_wr = 1;  m2_rd = 6;  m2_ld = 1;      expect("rs2 = load in MEM2: f2=10", 32'h55, 32'hx,     2'b00, 2'b10, 0);
        m1_v = 1;  m1_wr = 1;  m1_rd = 6;  m1_ld = 1;      expect("rs2 = load in MEM1: stall", 32'h55, 32'hx,     2'b00, 2'b00, 1);

        // ---- priority: the youngest writer wins ----------------------------------------------
        {ex2_v, m1_v, m2_v, wb_v} = 4'b1111; {ex2_wr, m1_wr, m2_wr, wb_wr} = 4'b1111; {ex2_rd, m1_rd, m2_rd, wb_rd} = {4{5'd5}};
                                                           expect("EX2 > MEM1 > MEM2 > WB", 32'hE2E2E2E2, 32'h66, 2'b00, 2'b00, 0);
        {m1_v, wb_v} = 2'b11; {m1_wr, wb_wr} = 2'b11; m1_rd = 5; wb_rd = 5;
                                                           expect("MEM1 > WB",              32'h31313131, 32'h66, 2'b00, 2'b00, 0);
        {m2_v, wb_v} = 2'b11; {m2_wr, wb_wr} = 2'b11; m2_rd = 5; wb_rd = 5;
                                                           expect("MEM2 > WB",              32'h32323232, 32'h66, 2'b00, 2'b00, 0);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 5; m2_v = 1; m2_wr = 1; m2_rd = 5; m2_ld = 1;
                                                           expect("EX1 newer than a MEM2 load", 32'hx,    32'h66, 2'b01, 2'b00, 0);
        ex2_v = 1; ex2_wr = 1; ex2_rd = 5; m2_v = 1; m2_wr = 1; m2_rd = 5; m2_ld = 1;
                                                           expect("EX2 newer than a MEM2 load", 32'hE2E2E2E2, 32'h66, 2'b00, 2'b00, 0);

        // ---- ignored producers -------------------------------------------------------------
        ex1_v = 0; ex1_wr = 1; ex1_rd = 5; ex1_ld = 1;     expect("invalid stage ignored",  32'h55, 32'h66, 2'b00, 2'b00, 0);
        ex2_v = 1; ex2_wr = 0; ex2_rd = 5;                 expect("non-writing stage ignored", 32'h55, 32'h66, 2'b00, 2'b00, 0);

        // ---- immediate instruction: the rs2 field is not a register ----------------------
        load_id(ADDI_3_5_6, 1);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 6; ex1_ld = 1;     expect("addi: load to x6 no stall", 32'hx,     32'h6,  2'b00, 2'b00, 0);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 5; ex1_ld = 1;     expect("addi: load to x5 stalls",   32'hx,     32'h6,  2'b01, 2'b00, 1);

        // ---- a bubble in ID never stalls --------------------------------------------------
        load_id(ADD_3_5_6, 0);
        ex1_v = 1; ex1_wr = 1; ex1_rd = 5; ex1_ld = 1;     expect("bubble in ID: no stall", 32'hx,  32'hx,  2'b01, 2'b00, 0);

        if (errors == 0) $display("PASS tb_id_hazard (%0d cases)", n);
        else             $display("FAIL tb_id_hazard errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_id_hazard timeout"); $finish; end
endmodule
