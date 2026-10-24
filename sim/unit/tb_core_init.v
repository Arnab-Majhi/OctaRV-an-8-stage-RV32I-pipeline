`timescale 1ns/1ps
// tb_core_init: start-up of the whole pipeline (soc8, on-chip memories, no predictor).
// The register file is filled with garbage first (LUTRAM has no reset), the
// instruction memory with nops. Checks: `running` rises exactly 32 cycles after
// reset, every register (x0..x31) is 0 afterwards, the PC then counts 0, 4, 8, ...,
// and the nops commit in order starting at address 0.
module tb_core_init;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst_n = 0;
    wire [31:0] cnt_out;
    wire        exception;

    soc8 #(.BP_EN(0), .MEM_MODE(0), .AW(14), .IMEM_HEX(""), .DMEM_HEX("")) DUT (
        .clk(clk), .rst_n(rst_n), .cnt_clear(1'b0), .cnt_sel(4'd0), .cnt_out(cnt_out),
        .exception(exception),
        .dbg_pc(), .dbg_running(), .dbg_taken(), .dbg_pred_taken(), .dbg_ctrl(),
        .dbg_mispredict(), .dbg_lu_stall(), .dbg_i_stall(), .dbg_d_stall(),
        .dbg_d_access(), .dbg_d_miss(), .dbg_i_miss(),
        .dbg_st(), .dbg_st_addr(), .dbg_st_data());

    integer errors = 0, i, cyc, commits = 0;
    reg [31:0] expect_pc, commit_pc = 0;

    // nops must commit in order from address 0 (checked from reset on)
    always @(posedge clk) if (DUT.u_core.c_valid) begin
        if (DUT.u_core.c_pc !== commit_pc || DUT.u_core.c_we !== 1'b0) begin
            errors = errors + 1; $display("ERROR commit pc=%h we=%b, expected pc=%h", DUT.u_core.c_pc, DUT.u_core.c_we, commit_pc);
        end
        commit_pc = commit_pc + 4; commits = commits + 1;
    end

    initial begin
        for (i = 0; i < 4096; i = i + 1) DUT.g_tcm.u_ip.mem[i] = 32'h00000013;   // nop
        for (i = 0; i < 32; i = i + 1)   DUT.u_core.u_id.u_rf.rf[i] = 32'hDEAD0000 + i;
        repeat (3) @(negedge clk);
        rst_n = 1;

        // 1. running rises after exactly 32 cycles
        cyc = 0;
        while (!DUT.u_core.running) begin @(posedge clk); #1; cyc = cyc + 1; end   // sample after the edge
        if (cyc != 32) begin errors = errors + 1; $display("ERROR running after %0d cycles, expected 32", cyc); end

        // 2. every register was cleared
        #1;
        for (i = 0; i < 32; i = i + 1)
            if (DUT.u_core.u_id.u_rf.rf[i] !== 32'h0) begin
                errors = errors + 1; $display("ERROR x%0d = %h after the sweep", i, DUT.u_core.u_id.u_rf.rf[i]);
            end

        // 3. the PC counts 0, 4, 8, ... once running
        expect_pc = 0;
        repeat (10) begin
            @(negedge clk);
            if (DUT.u_core.pc_if1 !== expect_pc) begin
                errors = errors + 1; $display("ERROR IF1 PC %h, expected %h", DUT.u_core.pc_if1, expect_pc);
            end
            expect_pc = expect_pc + 4;
        end

        // 4. one nop commits every cycle once the pipeline is full (8 stages)
        repeat (40) @(posedge clk);
        if (commits < 40) begin errors = errors + 1; $display("ERROR only %0d commits in 50 running cycles", commits); end

        if (errors == 0) $display("PASS tb_core_init (running after 32 cycles, %0d nops committed)", commits);
        else             $display("FAIL tb_core_init errors=%0d", errors);
        $finish;
    end
    // watchdog: a test that hangs (a stall that never ends) fails instead of running forever
    initial begin #2_000_000; $display("FAIL tb_core_init timeout"); $finish; end
endmodule
