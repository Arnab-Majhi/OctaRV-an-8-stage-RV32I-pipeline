`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// sa_ctrl: control of the systolic array.
//   IDLE -> LOAD (clear accumulators) -> COMPUTE (feed A and B) ->
//   DRAIN (copy C out, one word per cycle) -> DONE (until the next START)
//
// Feeding: at count t, row i gets A[i][t-i] and column j gets B[t-j][j], zero
// outside 0..3. So A[i][k] and B[k][j] meet in PE(i, j), t = i + j + k later.
// The last pair enters at t = 6 and reaches PE(3,3) 3 cycles later; the feeder
// register and the two PE registers add 2 more edges, so C is complete after
// t = 11. One matrix takes 1 + 12 + 16 = 29 cycles.
////////////////////////////////////////////////////////////////////////////
module sa_ctrl (
    input              clk,
    input              rst_n,
    input              start,               // ignored unless idle or done
    input      [127:0] a_flat,              // [8*(4*i + j) +: 8] = A[i][j]
    input      [127:0] b_flat,              // [8*(4*k + j) +: 8] = B[k][j]
    output reg [ 31:0] a_west,
    output reg [ 31:0] b_north,
    output             clr,
    output             busy,
    output             done,
    output reg [ 31:0] cycles,
    output             c_we,
    output     [  3:0] c_idx
);
    localparam S_IDLE = 3'd0, S_LOAD = 3'd1, S_COMPUTE = 3'd2, S_DRAIN = 3'd3, S_DONE = 3'd4;
    localparam T_LAST = 4'd11;

    reg [2:0] st;
    reg [3:0] t;

    always @(posedge clk) begin
        if (!rst_n) begin
            st     <= S_IDLE;
            t      <= 4'd0;
            cycles <= 32'd0;
        end else begin
            case (st)
                S_LOAD: st <= S_COMPUTE;
                S_COMPUTE: begin
                    t <= (t == T_LAST) ? 4'd0 : t + 4'd1;
                    if (t == T_LAST) st <= S_DRAIN;
                end
                S_DRAIN: begin
                    t <= t + 4'd1;
                    if (t == 4'd15) st <= S_DONE;
                end
                default: ;                  // S_IDLE, S_DONE: wait for START
            endcase
            if (!busy && start) begin
                st     <= S_LOAD;
                t      <= 4'd0;
                cycles <= 32'd0;
            end else if (busy) begin
                cycles <= cycles + 32'd1;
            end
        end
    end

    assign busy  = (st == S_LOAD) || (st == S_COMPUTE) || (st == S_DRAIN);
    assign done  = (st == S_DONE);
    assign clr   = (st == S_LOAD);
    assign c_we  = (st == S_DRAIN);
    assign c_idx = t;

    genvar g;
    generate
        for (g = 0; g < 4; g = g + 1) begin : g_feed
            wire [1:0] k  = t - g;          // element index, valid while on = 1
            wire       on = (st == S_COMPUTE) && (t >= g) && (t < g + 4);
            always @(posedge clk) begin
                a_west[8*g +: 8]  <= on ? a_flat[8*(4*g + k) +: 8] : 8'h00;
                b_north[8*g +: 8] <= on ? b_flat[8*(4*k + g) +: 8] : 8'h00;
            end
        end
    endgenerate
endmodule
