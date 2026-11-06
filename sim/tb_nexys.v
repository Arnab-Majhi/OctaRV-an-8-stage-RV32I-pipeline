`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// tb_nexys: simulates the board top level (top_nexys) as configured for the
// Nexys A7 demo, including the BUFGCE clock gate.
//   1. full-speed mode: the program runs to completion while every committed
//      instruction is checked against the reference model
//   2. step mode: each BTNC press must give exactly one CPU clock
//   3. lab view (SW[12] up): reset in step mode, the register clear runs
//      without presses, then every press moves the PC shown on LED[15:0]
////////////////////////////////////////////////////////////////////////////
module tb_nexys;
    parameter AW = 14;
    localparam W = 1 << (AW - 2);

    reg clk100 = 1'b0;
    always #5 clk100 = ~clk100;
    reg        resetn = 1'b0, btnc = 1'b0, btnu = 1'b0;
    reg [15:0] sw = 16'h8001;                // full speed, display = instructions
    wire [15:0] led;
    wire [6:0]  seg;
    wire [7:0]  an;

`ifdef LAB_MEM
    localparam MM = 0;                       // xvlog -d LAB_MEM: lab demo build (on-chip memory)
`else
    localparam MM = 1;
`endif
`ifdef SA_ON
    localparam SAE = 1;                      // xvlog -d SA_ON: accelerator build
`else
    localparam SAE = 0;
`endif
    top_nexys #(.DB_BITS(4), .MEM_MODE(MM), .SA_EN(SAE)) top (
        .clk100(clk100), .cpu_resetn(resetn), .btnc(btnc), .btnu(btnu), .sw(sw),
        .led(led), .led16_r(), .led16_g(), .led16_b(), .led17_r(), .led17_g(), .led17_b(),
        .seg(seg), .dp(), .an(an));

    // ---- reference model, checked on CPU clock edges -----------------------
    reg [31:0] IM [0:W-1];
    reg [31:0] DM [0:W-1];
    reg [31:0] X  [0:31];
    reg [31:0] PC;
    integer    icount;
    reg        s_we;   reg [4:0]  s_rd;   reg [31:0] s_val;
    reg        s_st;   reg [31:0] s_addr; reg [31:0] s_data; reg [3:0] s_strb;
    reg [31:0] s_npc;  reg [31:0] s_instr; reg s_ill;
    `include "iss.vh"

    integer i, errors, ended, cpu_edges;
    initial begin
        $readmemh("imem.hex", IM);
        $readmemh("dmem.hex", DM);
        for (i = 0; i < 32; i = i + 1) X[i] = 32'h0;
        PC = 0; icount = 0; errors = 0; ended = 0; cpu_edges = 0;
    end

    always @(posedge top.cpu_clk) begin
        cpu_edges = cpu_edges + 1;
        if (top.u_soc.u_core.c_valid && !ended) begin
            if (top.u_soc.u_core.c_pc !== PC) begin
                $display("MISMATCH pc dut=%h iss=%h after %0d instr", top.u_soc.u_core.c_pc, PC, icount);
                errors = errors + 1; ended = 1;
            end else begin
                mmio_load = top.u_soc.u_core.c_wdata;
                iss_step;
                if (top.u_soc.u_core.c_we !== s_we ||
                    (s_we && (top.u_soc.u_core.c_rd !== s_rd || top.u_soc.u_core.c_wdata !== s_val))) begin
                    $display("MISMATCH reg @pc=%h: dut x%0d=%h iss x%0d=%h", top.u_soc.u_core.c_pc,
                             top.u_soc.u_core.c_rd, top.u_soc.u_core.c_wdata, s_rd, s_val);
                    errors = errors + 1; ended = 1;
                end else if (PC == 32'h0) ended = 1;
            end
        end
    end

    integer c0;
    initial begin
        #200 resetn = 1'b1;

        // 1. full speed: run the program once
        wait (ended == 1 || $time > 20_000_000);
        $display("FULL  : program %0s after %0d instructions, %0d CPU clocks, errors=%0d, a0=%0d",
                 (ended && errors == 0) ? "finished OK" : "FAILED", icount, cpu_edges, errors, $signed(X[10]));
        $display("FULL  : counters cycles=%0d instret=%0d dmiss=%0d mispred=%0d, display value=%0d",
                 top.u_soc.cnt[0], top.u_soc.cnt[1], top.u_soc.cnt[7], top.u_soc.cnt[3], top.val);

        if (SAE != 0) begin                  // accelerator registers on the display
            sw = 16'h800E; repeat (20) @(posedge clk100);
            $write("FULL  : display E (USER) = %h", top.val);
            sw = 16'h800F; repeat (20) @(posedge clk100);
            $display(", display F (CYCLES) = %0d", top.val);
        end

        // 2. step mode: 5 presses must give exactly 5 CPU clocks
        sw = 16'h0000;
        repeat (50) @(posedge clk100);
        c0 = cpu_edges;
        repeat (5) begin
            btnc = 1'b1; repeat (100) @(posedge clk100);
            btnc = 1'b0; repeat (100) @(posedge clk100);
        end
        $display("STEP  : 5 presses -> %0d CPU clocks (%0s)", cpu_edges - c0,
                 (cpu_edges - c0 == 5) ? "OK" : "WRONG");
        c0 = cpu_edges;
        repeat (500) @(posedge clk100);
        $display("STEP  : no press for 500 cycles -> %0d CPU clocks (%0s)", cpu_edges - c0,
                 (cpu_edges - c0 == 0) ? "OK" : "WRONG");
        $display("LEDS  : led=%b an=%b seg=%b", led, an, seg);

        // 3. lab view: step mode + PC on all 16 LEDs, reset, no presses
        sw = 16'h1000;
        resetn = 1'b0; repeat (20) @(posedge clk100); resetn = 1'b1;
        repeat (1000) @(posedge clk100);
        $display("LAB   : after reset, no press: running=%b, LED=%h, PC=%h (%0s)", top.running, led,
                 top.dbg_pc, (top.running && led == top.dbg_pc[15:0]) ? "OK" : "WRONG");
        $write("LAB   : PC on LEDs, one press each:");
        c0 = 0;                              // press at which the first instruction commits
        for (i = 1; i <= 26; i = i + 1) begin
            btnc = 1'b1; repeat (100) @(posedge clk100);
            btnc = 1'b0; repeat (100) @(posedge clk100);
            $write(" %h", led);
            if (c0 == 0 && top.u_soc.cnt[1] != 0) c0 = i;
        end
        $display("");
        $display("LAB   : first instruction committed at press %0d", c0);
        $finish;
    end
endmodule
