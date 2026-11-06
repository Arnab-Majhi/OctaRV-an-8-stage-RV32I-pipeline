`timescale 1ns/1ps
// tb_sa_mmio: the register interface: byte writes and read back, a store only
// counts with adv, the load word holds until the next adv, STATUS, CYCLES,
// no writes to A and B while busy, C stays readable and stable.
module tb_sa_mmio;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0, valid = 0, store = 0, adv = 1;
    reg [7:0] addr = 0;
    reg [31:0] wdata = 0;
    reg [3:0] wstrb = 0;
    wire [31:0] rdata, cycles, user;
    sa_mmio dut (.clk(clk), .rst_n(rst_n), .valid(valid), .store(store), .addr(addr),
                 .wdata(wdata), .wstrb(wstrb), .adv(adv), .rdata(rdata), .cycles(cycles), .user(user));

    integer errors = 0, checks = 0;

    task wr; input [7:0] a; input [31:0] d; input [3:0] s;
        begin
            @(negedge clk) valid = 1; store = 1; addr = a; wdata = d; wstrb = s;
            @(negedge clk) valid = 0; store = 0; wstrb = 0;
        end
    endtask

    task expect_rd; input [7:0] a; input [31:0] want;
        begin
            @(negedge clk) valid = 1; store = 0; addr = a;
            @(negedge clk) valid = 0;        // the word is now in "MEM2"
            checks = checks + 1;
            if (rdata !== want) begin
                errors = errors + 1;
                $display("ERROR read %h: got %h, want %h", a, rdata, want);
            end
        end
    endtask

    integer n;
    initial begin
        repeat (12) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        expect_rd(8'h04, 32'h0);             // idle
        expect_rd(8'h0C, 32'h0);

        // USER, A, B: whole words and single bytes
        wr(8'h0C, 32'h12345678, 4'hF);  expect_rd(8'h0C, 32'h12345678);
        checks = checks + 1; if (user !== 32'h12345678) begin errors = errors + 1; $display("ERROR user output"); end
        wr(8'h0C, 32'hAAAAAAAA, 4'b0010); expect_rd(8'h0C, 32'h1234AA78);
        for (n = 0; n < 4; n = n + 1) begin
            wr(8'h10 + 4*n, 32'h01010101 * (n + 1), 4'hF);
            wr(8'h20 + 4*n, 32'h10101010 * (n + 1), 4'hF);
        end
        for (n = 0; n < 4; n = n + 1) begin
            expect_rd(8'h10 + 4*n, 32'h01010101 * (n + 1));
            expect_rd(8'h20 + 4*n, 32'h10101010 * (n + 1));
        end

        // a store with adv = 0 (pipeline stalled) has not happened yet
        @(negedge clk) valid = 1; store = 1; addr = 8'h0C; wdata = 32'hDEADBEEF; wstrb = 4'hF; adv = 0;
        repeat (3) @(negedge clk);
        checks = checks + 1; if (user !== 32'h1234AA78) begin errors = errors + 1; $display("ERROR write without adv"); end
        adv = 1;
        @(negedge clk) valid = 0; store = 0; wstrb = 0;
        checks = checks + 1; if (user !== 32'hDEADBEEF) begin errors = errors + 1; $display("ERROR write with adv"); end

        // the load word holds while adv = 0
        expect_rd(8'h0C, 32'hDEADBEEF);
        adv = 0; addr = 8'h10; valid = 1;
        repeat (3) @(negedge clk);
        checks = checks + 1; if (rdata !== 32'hDEADBEEF) begin errors = errors + 1; $display("ERROR rdata not held"); end
        valid = 0; adv = 1;

        // a small A x B: A = 1,2,3,4 in every element of a row, B = 16,32,...
        // START only on bit 0 of byte 0
        wr(8'h00, 32'h0, 4'hF);
        wr(8'h00, 32'h1, 4'b0010);
        expect_rd(8'h04, 32'h0);
        wr(8'h00, 32'h1, 4'hF);
        expect_rd(8'h04, 32'h2);             // BUSY
        wr(8'h10, 32'h7F7F7F7F, 4'hF);       // ignored while busy
        wr(8'h20, 32'h7F7F7F7F, 4'hF);
        expect_rd(8'h10, 32'h01010101);
        expect_rd(8'h20, 32'h10101010);
        repeat (40) @(negedge clk);
        expect_rd(8'h04, 32'h1);             // DONE
        expect_rd(8'h08, 32'd29);
        checks = checks + 1; if (cycles !== 32'd29) begin errors = errors + 1; $display("ERROR cycles output"); end

        // A rows hold 1,2,3,4; B rows hold 0x10,0x20,0x30,0x40 (signed INT8)
        // C[i][j] = (i+1) x (16 + 32 + 48 + 64) = (i+1) x 160
        for (n = 0; n < 16; n = n + 1) expect_rd(8'h40 + 4*n, 160 * (n / 4 + 1));
        for (n = 0; n < 16; n = n + 1) expect_rd(8'h40 + 4*n, 160 * (n / 4 + 1));

        // unused offsets read 0; a store to C does nothing
        expect_rd(8'h30, 32'h0);
        expect_rd(8'h80, 32'h0);
        wr(8'h40, 32'hFFFFFFFF, 4'hF);
        expect_rd(8'h40, 32'd160);
        // DONE stays 1 until the next START
        expect_rd(8'h04, 32'h1);
        wr(8'h00, 32'h1, 4'hF);
        expect_rd(8'h04, 32'h2);

        if (errors == 0) $display("PASS tb_sa_mmio (%0d checks)", checks);
        else             $display("FAIL tb_sa_mmio errors=%0d", errors);
        $finish;
    end

    initial begin
        #1000000 $display("FAIL tb_sa_mmio timeout"); $finish;
    end
endmodule
