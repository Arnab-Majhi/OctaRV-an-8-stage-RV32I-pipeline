`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// Nexys A7-100T demo for the 8-stage RV32I core with branch prediction and
// L1 caches (in front of a 25-cycle main memory).
//
//   SW[15:14]  clock mode   00 = step (BTNC = one CPU clock)
//                           01 = slow (8 CPU clocks per second, 1 with SW[13] up)
//                           1x = full speed (100 MHz)
//   SW[13]     slow mode at 1 Hz, as in the lab's 3-stage board demo
//   SW[12]     LED[15:0] = PC[15:0], as in the lab's 3-stage board demo
//   SW[4]      7-segment format: 0 = decimal, 1 = hex
//   SW[3:0]    7-segment value:
//              0 cycles        1 instructions   2 branches+jumps  3 mispredicts
//              4 I$ accesses   5 I$ misses      6 D$ accesses     7 D$ misses
//              8 load-use stalls 9 I-miss stalls A D-miss stalls  B taken
//              C D$ write-backs  D current PC
//              E accelerator USER register (PASS = 0x600D, read it in hex)
//              F accelerator cycles for the last matrix
//   BTNU       clear the counters (applied at the next CPU clock)
//   CPU_RESETN reset the CPU (the 32-cycle register-file clear after reset
//              always runs at full speed, so the PC starts moving at once)
//
//   LED[15] branch/jump in EX2 taken        LED[14] it was predicted taken
//   LED[13] mispredict (pipeline flush)     LED[12] load-use stall
//   LED[11] I-cache miss stall              LED[10] D-cache miss stall
//   LED[9:0] PC[11:2]                       (with SW[12] up: LED[15:0] = PC[15:0])
//   RGB LD16 (D-cache): green = access hits, red = miss (waiting for memory)
//   RGB LD17 (branch) : green = predicted correctly, red = mispredicted
// In full-speed mode the event LEDs are stretched so short events stay visible.
////////////////////////////////////////////////////////////////////////////
module top_nexys #(
    parameter IMEM_HEX = "imem.hex",
    parameter DMEM_HEX = "dmem.hex",
    parameter IC_LINES = 16,                 // 256-byte caches so misses are visible
    parameter DC_LINES = 16,
    parameter LATENCY  = 25,
    parameter DB_BITS  = 20,                 // button debounce: 2^20 clocks = ~10 ms
    parameter MEM_MODE = 1,                  // 1: caches + slow memory; 0: 1-cycle on-chip memory (lab demo)
    parameter SA_EN    = 0                   // 1: systolic accelerator
)(
    input             clk100,
    input             cpu_resetn,
    input             btnc,
    input             btnu,
    input      [15:0] sw,
    output reg [15:0] led,
    output            led16_r, led16_g, led16_b,
    output            led17_r, led17_g, led17_b,
    output reg [ 6:0] seg,                   // {CG,CF,CE,CD,CC,CB,CA}, active low
    output            dp,
    output reg [ 7:0] an
);
  // ---------------------------------------------------------------------
    // input synchronisers + button debounce (100 MHz domain)
    // ---------------------------------------------------------------------
    reg [2:0] rs_sync;  reg [15:0] sw_q, sw_s;
    always @(posedge clk100) begin
        rs_sync <= {rs_sync[1:0], cpu_resetn};
        sw_q <= sw; sw_s <= sw_q;
    end
    wire rst_btn = !rs_sync[2];

    reg [1:0]  c_sync, u_sync;
    reg [DB_BITS-1:0] c_cnt, u_cnt;          // stable time before a press counts
    reg        c_db, u_db, c_db_q;
    always @(posedge clk100) begin
        c_sync <= {c_sync[0], btnc};
        u_sync <= {u_sync[0], btnu};
        if (c_sync[1] == c_db) c_cnt <= 0; else if (&c_cnt) begin c_db <= c_sync[1]; c_cnt <= 0; end else c_cnt <= c_cnt + 1'b1;
        if (u_sync[1] == u_db) u_cnt <= 0; else if (&u_cnt) begin u_db <= u_sync[1]; u_cnt <= 0; end else u_cnt <= u_cnt + 1'b1;
        c_db_q <= c_db;
    end
    wire step_pulse = c_db && !c_db_q;
 // ---------------------------------------------------------------------
    // CPU clock: 100 MHz gated by a BUFGCE (glitch-free, timed by Vivado)
    // ---------------------------------------------------------------------
    wire       full = sw_s[15];
    wire       slow = !sw_s[15] && sw_s[14];
    wire [26:0] slow_max = sw_s[13] ? 27'd99_999_999 : 27'd12_499_999;   // 1 Hz or 8 Hz
    reg  [26:0] slow_cnt;
    reg         slow_tick;
    always @(posedge clk100) begin
        slow_tick <= 1'b0;
        if (slow_cnt >= slow_max) begin slow_cnt <= 27'd0; slow_tick <= 1'b1; end
        else slow_cnt <= slow_cnt + 1'b1;
    end

    reg [3:0] rst_hold;                      // keep the CPU clock running during reset
    always @(posedge clk100)
        if (rst_btn) rst_hold <= 4'hF; else if (rst_hold != 0) rst_hold <= rst_hold - 1'b1;

    reg cpu_ce;
    always @(posedge clk100)
        cpu_ce <= full || (rst_hold != 0) || (slow ? slow_tick : step_pulse);

    // the register-file clear (core not yet running) needs no button presses;
    // `running` comes from a flip-flop on cpu_clk, so the clock stops exactly
    // at the first instruction fetch
    wire running;
    wire cpu_clk;
    BUFGCE u_bufgce (.I(clk100), .CE(cpu_ce || !running), .O(cpu_clk));

    reg [1:0] cpu_rst;
    always @(posedge cpu_clk) cpu_rst <= {cpu_rst[0], !(rst_hold != 0)};

// ---------------------------------------------------------------------
// SoC
// ---------------------------------------------------------------------
    wire [31:0] cnt_out, dbg_pc, sa_user, sa_cycles;
    wire        exc, taken, ptaken, ctrl, mispred, lu, istall, dstall;
    wire        dacc, dmiss, imiss;

    soc8 #(
        .BP_EN(1), .MEM_MODE(MEM_MODE), .LATENCY(LATENCY), .SA_EN(SA_EN),
        .IC_LINES(IC_LINES), .DC_LINES(DC_LINES), .DC_WB(1),
        .IMEM_HEX(IMEM_HEX), .DMEM_HEX(DMEM_HEX)
   ) u_soc (
    .clk(cpu_clk), .rst_n(cpu_rst[1]), .cnt_clear(u_db),
    .cnt_sel(sw_s[3:0]), .cnt_out(cnt_out), .exception(exc),
    .dbg_pc(dbg_pc), .dbg_running(running), .dbg_taken(taken),
    .dbg_pred_taken(ptaken), .dbg_ctrl(ctrl), .dbg_mispredict(mispred),
    .dbg_lu_stall(lu), .dbg_i_stall(istall), .dbg_d_stall(dstall),
   .dbg_d_access(dacc), .dbg_d_miss(dmiss), .dbg_i_miss(imiss),
        .dbg_st(), .dbg_st_addr(), .dbg_st_data(),
        .dbg_sa_user(sa_user), .dbg_sa_cycles(sa_cycles)
    );
     // ---------------------------------------------------------------------
    // event LEDs (stretched ~20 ms in full-speed mode)
    // ---------------------------------------------------------------------
    wire [7:0] ev_now = { taken && ctrl, ptaken && ctrl, mispred, lu, istall, dstall,
                          ctrl && !mispred,              // branch predicted correctly
                          dacc && !dstall };             // D-cache access that hits
    reg  [20:0] str [0:7];
    reg  [7:0]  ev_led;
    integer i;
    always @(posedge clk100)
        for (i = 0; i < 8; i = i + 1) begin
            if (ev_now[i]) str[i] <= 21'h1F_FFFF; else if (str[i] != 0) str[i] <= str[i] - 1'b1;
            ev_led[i] <= full ? (str[i] != 0) : ev_now[i];
        end

    always @(posedge clk100) led <= sw_s[12] ? dbg_pc[15:0] : {ev_led[7:2], dbg_pc[11:2]};
 // RGB LEDs, dimmed to 1/16 duty (they are very bright)
    reg [3:0] pwm;
    always @(posedge clk100) pwm <= pwm + 1'b1;
    wire dim = (pwm == 4'd0);
    assign led16_g = dim && ev_led[0];
    assign led16_r = dim && ev_led[2];
    assign led16_b = 1'b0;
    assign led17_g = dim && ev_led[1] && !ev_led[5];
    assign led17_r = dim && ev_led[5];
    assign led17_b = 1'b0;
     // ---------------------------------------------------------------------
    // 7-segment display: selected counter (or PC), decimal or hex
    // ---------------------------------------------------------------------
    reg [31:0] val;
    always @(posedge clk100)
        val <= (sw_s[3:0] == 4'hD) ? dbg_pc :
               (sw_s[3:0] == 4'hE) ? sa_user :
               (sw_s[3:0] == 4'hF) ? sa_cycles : cnt_out;

    // sequential binary -> BCD (double dabble), restarted continuously
    reg [31:0] bin;   reg [39:0] bcd, bcd_out;   reg [5:0] bit_i;
    integer d;
    reg [39:0] t;
    always @(posedge clk100) begin
        if (bit_i == 6'd0) begin
            bin <= val; bcd <= 40'h0; bit_i <= 6'd32;
        end else begin
            t = bcd;
            for (d = 0; d < 10; d = d + 1)
                if (t[4*d +: 4] > 4'd4) t[4*d +: 4] = t[4*d +: 4] + 4'd3;
            bcd <= {t[38:0], bin[31]};
            bin <= {bin[30:0], 1'b0};
            bit_i <= bit_i - 1'b1;
            if (bit_i == 6'd1) bcd_out <= {t[38:0], bin[31]};
        end
    end

     wire [31:0] digits = sw_s[4] ? val : bcd_out[31:0];

    reg [16:0] scan;
    always @(posedge clk100) scan <= scan + 1'b1;
    wire [2:0] dsel = scan[16:14];
    wire [3:0] nib  = digits[4*dsel +: 4];
    always @(posedge clk100) begin
        an <= ~(8'b1 << dsel);
        case (nib)
            4'h0: seg <= 7'b1000000;  4'h1: seg <= 7'b1111001;
            4'h2: seg <= 7'b0100100;  4'h3: seg <= 7'b0110000;
            4'h4: seg <= 7'b0011001;  4'h5: seg <= 7'b0010010;
            4'h6: seg <= 7'b0000010;  4'h7: seg <= 7'b1111000;
            4'h8: seg <= 7'b0000000;  4'h9: seg <= 7'b0010000;
            4'hA: seg <= 7'b0001000;  4'hB: seg <= 7'b0000011;
            4'hC: seg <= 7'b1000110;  4'hD: seg <= 7'b0100001;
            4'hE: seg <= 7'b0000110;  default: seg <= 7'b0001110;
        endcase
    end
    assign dp = !(exc && dsel == 3'd0);      // decimal point 0 = illegal instruction seen

// power-up values (FPGA flip-flops start at these; also makes simulation
   // match the board). rs_sync = 0 means reset is active right after power-up.
    initial begin
        rs_sync = 3'b000; sw_q = 16'h0; sw_s = 16'h0;
        c_sync = 2'b00; u_sync = 2'b00; c_cnt = 0; u_cnt = 0;
        c_db = 1'b0; u_db = 1'b0; c_db_q = 1'b0;
        slow_cnt = 27'd0; slow_tick = 1'b0; rst_hold = 4'hF; cpu_ce = 1'b1; cpu_rst = 2'b00;
        for (i = 0; i < 8; i = i + 1) str[i] = 21'h0;
        ev_led = 8'h0; led = 16'h0; pwm = 4'h0; val = 32'h0;
        bin = 32'h0; bcd = 40'h0; bcd_out = 40'h0; bit_i = 6'd0; scan = 17'h0;
        seg = 7'h7F; an = 8'hFF;
    end
endmodule
