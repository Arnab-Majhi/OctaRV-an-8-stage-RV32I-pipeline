`timescale 1ns/1ps
// Combinational blocks shared by every pipeline of the split study (p3..p8),
// so that only the pipeline registers differ between the steps.

// ---- decode ---------------------------------------------------------------
module dec (
    input      [31:0] i,
    output     [ 4:0] rs1, rs2, rd,
    output reg [31:0] imm,
    output            lui, auipc, jal, jalr, br, ld, st, opi, opr,
    output     [ 2:0] f3,       // raw funct3 (branch / load / store)
    output     [ 2:0] af3,      // ALU funct3 (LUI / AUIPC use ADD)
    output            sub, sra,
    output            wr,       // writes a register (rd != 0)
    output            use1, use2,
    output            ill
);
    wire [6:0] op = i[6:0];
    assign rs1 = i[19:15];
    assign rs2 = i[24:20];
    assign rd  = i[11:7];
    assign f3  = i[14:12];
    assign lui   = op == 7'b0110111;
    assign auipc = op == 7'b0010111;
    assign jal   = op == 7'b1101111;
    assign jalr  = op == 7'b1100111;
    assign br    = op == 7'b1100011;
    assign ld    = op == 7'b0000011;
    assign st    = op == 7'b0100011;
    assign opi   = op == 7'b0010011;
    assign opr   = op == 7'b0110011;
    wire   fence = op == 7'b0001111;
    wire   legal = lui | auipc | jal | jalr | br | ld | st | opi | opr | fence;
    assign ill   = !legal;
    assign af3   = (lui | auipc) ? 3'd0 : f3;
    assign sub   = opr && i[30] && f3 == 3'd0;
    assign sra   = (opr || opi) && i[30] && f3 == 3'd5;
    assign wr    = (lui | auipc | jal | jalr | ld | opi | opr) && rd != 5'd0;
    assign use1  = jalr | br | ld | st | opi | opr;
    assign use2  = br | st | opr;
    always @(*) begin
        case (1'b1)
            lui, auipc: imm = {i[31:12], 12'h000};
            jal       : imm = {{12{i[31]}}, i[19:12], i[20], i[30:21], 1'b0};
            br        : imm = {{20{i[31]}}, i[7], i[30:25], i[11:8], 1'b0};
            st        : imm = {{21{i[31]}}, i[30:25], i[11:7]};
            default   : imm = {{21{i[31]}}, i[30:20]};
        endcase
    end
endmodule

// ---- ALU and branch condition ------------------------------------------------
module alu (
    input      [31:0] a, b,
    input      [ 2:0] af3,
    input             sub, sra,
    input      [ 2:0] bf3,
    output reg [31:0] res,
    output reg        cond
);
    wire [31:0] addsub = sub ? a - b : a + b;
    wire        lt_s   = $signed(a) < $signed(b);
    wire        lt_u   = a < b;
    wire [31:0] sra_r  = $signed(a) >>> b[4:0];
    always @(*) begin
        case (af3)
            3'd0: res = addsub;
            3'd1: res = a << b[4:0];
            3'd2: res = {31'b0, lt_s};
            3'd3: res = {31'b0, lt_u};
            3'd4: res = a ^ b;
            3'd5: res = sra ? sra_r : a >> b[4:0];
            3'd6: res = a | b;
            default: res = a & b;
        endcase
        case (bf3)
            3'd0: cond = a == b;
            3'd1: cond = a != b;
            3'd4: cond = lt_s;
            3'd5: cond = !lt_s;
            3'd6: cond = lt_u;
            3'd7: cond = !lt_u;
            default: cond = 1'b0;
        endcase
    end
endmodule

// ---- load alignment / sign extension -----------------------------------------
module ldal (
    input      [31:0] w,
    input      [ 2:0] f3,
    input      [ 1:0] a,
    output reg [31:0] v
);
    wire [ 7:0] by = w >> {a, 3'b000};
    wire [15:0] hw = a[1] ? w[31:16] : w[15:0];
    always @(*) begin
        case (f3)
            3'd0: v = {{24{by[7]}}, by};
            3'd1: v = {{16{hw[15]}}, hw};
            3'd4: v = {24'h0, by};
            3'd5: v = {16'h0, hw};
            default: v = w;
        endcase
    end
endmodule

// ---- store data replication / byte enables --------------------------------------
module stf (
    input      [31:0] d,
    input      [ 2:0] f3,
    input      [ 1:0] a,
    output reg [31:0] data,
    output reg [ 3:0] strb
);
    always @(*) begin
        case (f3[1:0])
            2'd0: begin data = {4{d[7:0]}};  strb = 4'b0001 << a; end
            2'd1: begin data = {2{d[15:0]}}; strb = a[1] ? 4'b1100 : 4'b0011; end
            default: begin data = d;         strb = 4'b1111; end
        endcase
    end
endmodule
