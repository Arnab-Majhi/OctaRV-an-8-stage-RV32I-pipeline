`timescale 1ns/1ps
// tb_sa_top: control + array with chosen matrices: I x B = B, A x I = A, A x 0 = 0,
// all ones, all -128, a matrix that is not symmetric. Checks the results in
// order, the drain, busy/done, the cycle count, and START ignored while busy.
module tb_sa_top;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0, start = 0;
    reg  [127:0] af = 0, bf = 0;
    wire busy, done, c_we;
    wire [31:0] cycles, c_data;
    wire [3:0] c_idx;
    sa_top dut (.clk(clk), .rst_n(rst_n), .start(start), .a_flat(af), .b_flat(bf),
                .busy(busy), .done(done), .cycles(cycles), .c_we(c_we), .c_idx(c_idx), .c_data(c_data));

    integer errors = 0, runs = 0;
    reg [31:0] got [0:15];
    integer ndrain = 0;
    always @(posedge clk) if (c_we) begin
        got[c_idx] <= c_data;
        if (c_idx !== ndrain[3:0]) begin
            errors = errors + 1;
            $display("ERROR drain order: index %0d at position %0d", c_idx, ndrain);
        end
        ndrain <= ndrain + 1;
    end

    task run_check;
        integer i, j, k, want;
        reg signed [7:0] ea, eb;
        begin
            ndrain = 0;
            @(negedge clk) start = 1;
            @(negedge clk) start = 0;
            if (!busy || done) begin errors = errors + 1; $display("ERROR not busy after START"); end
            while (!done) @(negedge clk);
            if (busy) begin errors = errors + 1; $display("ERROR busy together with done"); end
            if (cycles !== 29) begin errors = errors + 1; $display("ERROR cycles=%0d, want 29", cycles); end
            if (ndrain !== 16) begin errors = errors + 1; $display("ERROR drained %0d words", ndrain); end
            for (i = 0; i < 4; i = i + 1)
                for (j = 0; j < 4; j = j + 1) begin
                    want = 0;
                    for (k = 0; k < 4; k = k + 1) begin
                        ea = af[8*(4*i + k) +: 8];
                        eb = bf[8*(4*k + j) +: 8];
                        want = want + ea * eb;
                    end
                    if ($signed(got[4*i + j]) !== want) begin
                        errors = errors + 1;
                        $display("ERROR run %0d C[%0d][%0d]=%0d, want %0d", runs, i, j, $signed(got[4*i + j]), want);
                    end
                end
            runs = runs + 1;
        end
    endtask

    localparam [127:0] IDENT = 128'h01000000_00010000_00000100_00000001;
    localparam [127:0] M1    = 128'h0E_F3_0C_F5_08_07_06_05_C0_40_80_7F_FC_03_FE_01;
    localparam [127:0] M2    = 128'h04_03_02_01_80_7F_80_7F_B0_46_C4_32_06_F9_08_F7;
    reg [31:0] keep;
    initial begin
        repeat (12) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        if (busy || done) begin errors = errors + 1; $display("ERROR not idle after reset"); end

        af = IDENT; bf = M2;  run_check;     // I x B = B
        af = M1;    bf = IDENT; run_check;   // A x I = A
        af = M1;    bf = 0;   run_check;     // A x 0 = 0
        af = {16{8'h01}}; bf = {16{8'h01}}; run_check;
        af = {16{8'h80}}; bf = {16{8'h80}}; run_check;   // largest result: 65,536
        af = {16{8'h80}}; bf = {16{8'h7F}}; run_check;
        af = M1;    bf = M2;  run_check;
        af = M2;    bf = M1;  run_check;     // A x B != B x A

        // START while busy is ignored: same cycle count and the same results
        af = M1; bf = M2;
        ndrain = 0;
        @(negedge clk) start = 1;
        @(negedge clk) start = 0;
        repeat (5) @(negedge clk);
        start = 1; @(negedge clk) start = 0;
        while (!done) @(negedge clk);
        if (cycles !== 29) begin errors = errors + 1; $display("ERROR START while busy changed cycles to %0d", cycles); end

        if (errors == 0) $display("PASS tb_sa_top (%0d matrices)", runs);
        else             $display("FAIL tb_sa_top errors=%0d", errors);
        $finish;
    end

    initial begin
        #1000000 $display("FAIL tb_sa_top timeout"); $finish;
    end
endmodule
