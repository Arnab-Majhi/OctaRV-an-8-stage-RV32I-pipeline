`timescale 1ns/1ps
// tb_iport: on-chip instruction port (iport_tcm) on its own.
// A small IF1/IF2 model fetches a list of PCs. Checks: the instruction in IF2
// is the word at the IF2 PC, stall is never raised, and while the pipeline
// does not advance the IF2 instruction is held (the hold register), even
// though the block RAM keeps reading the next IF1 address.
module tb_iport;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;

    reg  [31:0] pc = 0;
    reg         adv = 0;
    wire        stall;
    wire [31:0] instr;

    iport_tcm #(.AW(14)) dut (.clk(clk), .rst_n(rst_n), .pc(pc), .adv(adv), .stall(stall), .instr(instr));

    function [31:0] word(input [31:0] a); word = 32'hA000_0000 | a[13:2]; endfunction

    integer errors = 0, i, checks = 0;
    reg [31:0] if2_pc;
    reg        if2_v = 0;

    always @(posedge clk) if (adv) begin if2_pc <= pc; if2_v <= 1; end

    // every cycle: IF2 must show the word of its PC
    always @(negedge clk) if (rst_n && if2_v) begin
        checks = checks + 1;
        if (instr !== word(if2_pc)) begin
            errors = errors + 1;
            $display("ERROR IF2 pc=%h instr=%h expected %h", if2_pc, instr, word(if2_pc));
        end
        if (stall !== 1'b0) begin errors = errors + 1; $display("ERROR stall raised"); end
    end

    reg [31:0] seq [0:9];
    initial begin
        for (i = 0; i < 4096; i = i + 1) dut.mem[i] = 32'hA000_0000 | i;
        seq[0] = 32'h00; seq[1] = 32'h04; seq[2] = 32'h08; seq[3] = 32'h0C; seq[4] = 32'h40;
        seq[5] = 32'h44; seq[6] = 32'h10; seq[7] = 32'h3FFC; seq[8] = 32'h00; seq[9] = 32'h04;
        repeat (2) @(negedge clk);
        rst_n = 1;

        for (i = 0; i < 10; i = i + 1) begin
            @(negedge clk); pc = seq[i]; adv = 1;
            if (i == 3 || i == 7) begin                 // stall 3 cycles with the next PC already in IF1
                @(negedge clk); adv = 0; pc = seq[i + 1];
                repeat (2) @(negedge clk);
            end
        end
        @(negedge clk) adv = 0;
        repeat (3) @(negedge clk);

        if (errors == 0) $display("PASS tb_iport (%0d cycle checks)", checks);
        else             $display("FAIL tb_iport errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_iport timeout"); $finish; end
endmodule
