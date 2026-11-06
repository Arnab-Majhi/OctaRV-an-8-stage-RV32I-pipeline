`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// soc8: core8 + memory system + performance counters
//
//   MEM_MODE = 0 : on-chip 1-cycle memories (TCM)          -> rows 2, 3
//   MEM_MODE = 1 : L1 I-cache + D-cache in front of slow_mem -> rows 4, 6
//   MEM_MODE = 2 : uncached, every access goes to slow_mem  -> row 5
//
// Instruction and data memories are separate (Harvard), as in the 3-stage.
//
//   SA_EN = 1 adds the 4x4 systolic accelerator at 0x0002_0000-0x0002_00FF
//   (sa_mmio, docs/mmio_map.md): those accesses bypass the data memory/cache.
////////////////////////////////////////////////////////////////////////////
module soc8 #(
    parameter BP_EN    = 1,
    parameter BTB_BITS = 6,
    parameter MEM_MODE = 0,
    parameter LATENCY  = 25,
    parameter IC_LINES = 64,                 // 64 x 16 B = 1 KB
    parameter DC_LINES = 64,
    parameter DC_WB    = 1,                  // D-cache policy: 1 write-back, 0 write-through
    parameter AW       = 14,                 // 16 KB instruction + 16 KB data
    parameter SA_EN    = 0,                  // 1 = systolic accelerator
    parameter IMEM_HEX = "imem.hex",
    parameter DMEM_HEX = "dmem.hex"
)(
    input             clk,
    input             rst_n,
    input             cnt_clear,
    input      [ 3:0] cnt_sel,
    output     [31:0] cnt_out,
    output            exception,
    // status for the board demo
    output     [31:0] dbg_pc,
    output            dbg_running,
    output            dbg_taken,
    output            dbg_pred_taken,
    output            dbg_ctrl,
    output            dbg_mispredict,
    output            dbg_lu_stall,
    output            dbg_i_stall,
    output            dbg_d_stall,
    output            dbg_d_access,
    output            dbg_d_miss,
    output            dbg_i_miss,
    // data-side store bus (kept visible so synthesis cannot trim the core)
    output            dbg_st,
    output     [31:0] dbg_st_addr,
    output     [31:0] dbg_st_data,
    // accelerator registers for the board display (0 when SA_EN = 0)
    output     [31:0] dbg_sa_user,
    output     [31:0] dbg_sa_cycles
);
    // ---------------------------------------------------------------------
    // core
    // ---------------------------------------------------------------------
    wire [31:0] if1_pc, if2_instr;
    wire        if1_adv, redirect, i_stall;
    wire        m1_valid, m1_load, m1_store, m1_adv, d_stall;
    wire [31:0] m1_addr, m1_wdata, m2_rdata;
    wire [31:0] ex2_addr;
    wire [ 3:0] m1_wstrb;
    wire        running;
    wire        ev_commit, ev_ctrl, ev_mispredict, ev_taken, ev_pred_taken;
    wire        ev_lu_stall, ev_i_stall, ev_d_stall;

    core8 #(.BP_EN(BP_EN), .BTB_BITS(BTB_BITS)) u_core (
        .clk          (clk),
        .rst_n        (rst_n),
        .if1_pc_o     (if1_pc),
        .if1_adv_o    (if1_adv),
        .redirect_o   (redirect),
        .i_stall      (i_stall),
        .if2_instr    (if2_instr),
        .m1_valid_o   (m1_valid),
        .m1_load_o    (m1_load),
        .m1_store_o   (m1_store),
        .m1_addr_o    (m1_addr),
        .m1_wdata_o   (m1_wdata),
        .m1_wstrb_o   (m1_wstrb),
        .m1_adv_o     (m1_adv),
        .ex2_addr_o   (ex2_addr),
        .d_stall      (d_stall),
        .m2_rdata     (m2_rdata),
        .running      (running),
        .ev_commit    (ev_commit),
        .ev_ctrl      (ev_ctrl),
        .ev_mispredict(ev_mispredict),
        .ev_taken     (ev_taken),
        .ev_pred_taken(ev_pred_taken),
        .ev_lu_stall  (ev_lu_stall),
        .ev_i_stall   (ev_i_stall),
        .ev_d_stall   (ev_d_stall),
        .exception    (exception),
        .c_valid      (), .c_pc   (), .c_instr(), .c_we   (), .c_rd   (),
        .c_wdata      (), .c_store(), .c_addr (), .c_sdata(), .c_sstrb()
    );

    wire ic_acc, ic_miss, dc_acc, dc_miss, dc_wb;

    // ---------------------------------------------------------------------
    // accelerator: address decode one stage early (the result moves into MEM1
    // with the address), so it adds no logic in front of the data port
    // ---------------------------------------------------------------------
    wire        dp_valid;                   // MEM1 valid as the data port sees it
    wire [31:0] dp_rdata;                   // word from the data port

    generate if (SA_EN != 0) begin : g_sa
        reg         m1_mmio, m2_mmio;
        wire [31:0] sa_rdata;
        always @(posedge clk) begin
            if (!d_stall) m1_mmio <= (ex2_addr[31:8] == 24'h000200);
            if (m1_adv)   m2_mmio <= m1_mmio;
        end
        sa_mmio u_mmio (
            .clk(clk), .rst_n(rst_n), .valid(m1_valid && m1_mmio), .store(m1_store),
            .addr(m1_addr[7:0]), .wdata(m1_wdata), .wstrb(m1_wstrb), .adv(m1_adv),
            .rdata(sa_rdata), .cycles(dbg_sa_cycles), .user(dbg_sa_user));
        assign dp_valid = m1_valid && !m1_mmio;
        assign m2_rdata = m2_mmio ? sa_rdata : dp_rdata;
    end else begin : g_no_sa
        assign dp_valid      = m1_valid;
        assign m2_rdata      = dp_rdata;
        assign dbg_sa_cycles = 32'h0;
        assign dbg_sa_user   = 32'h0;
    end endgenerate

    // ---------------------------------------------------------------------
    // memory system
    // ---------------------------------------------------------------------
    generate if (MEM_MODE == 0) begin : g_tcm
        iport_tcm #(.AW(AW), .HEX(IMEM_HEX)) u_ip (
            .clk(clk), .rst_n(rst_n), .pc(if1_pc), .adv(if1_adv),
            .stall(i_stall), .instr(if2_instr));
        dport_tcm #(.AW(AW), .HEX(DMEM_HEX)) u_dp (
            .clk(clk), .rst_n(rst_n), .valid(m1_valid), .load(m1_load),
            .store(m1_store), .addr(m1_addr), .wdata(m1_wdata), .wstrb(m1_wstrb),
            .adv(m1_adv), .stall(d_stall), .rdata(m2_rdata));
        assign ic_acc = if1_adv;  assign ic_miss = 1'b0;
        assign dc_acc = m1_valid && (m1_load || m1_store) && m1_adv;
        assign dc_miss = 1'b0;  assign dc_wb = 1'b0;
      
      end else if (MEM_MODE == 1) begin : g_cache
        wire        im_req, im_rvalid;
        wire [31:0] im_addr, im_rdata;
        icache #(.AW(AW), .LINES(IC_LINES)) u_ic (
            .clk(clk), .rst_n(rst_n), .pc(if1_pc), .adv(if1_adv),
            .redirect(redirect), .stall(i_stall), .instr(if2_instr),
            .mreq(im_req), .maddr(im_addr), .mrvalid(im_rvalid), .mrdata(im_rdata),
            .ev_access(ic_acc), .ev_miss(ic_miss));
        slow_mem #(.AW(AW), .LATENCY(LATENCY), .WRITABLE(0), .HEX(IMEM_HEX)) u_imem (
            .clk(clk), .rst_n(rst_n), .req(im_req), .we(1'b0), .line(1'b1),
            .addr(im_addr), .wdata(32'h0), .wstrb(4'h0), .wline(128'h0), .busy(),
            .rvalid(im_rvalid), .rdata(im_rdata), .wack());

        wire         dm_req, dm_we, dm_line, dm_rvalid, dm_wack;
        wire [ 31:0] dm_addr, dm_wdata, dm_rdata;
        wire [  3:0] dm_wstrb;
        wire [127:0] dm_wline;
        if (DC_WB != 0) begin : g_wb
            dcache_wb #(.AW(AW), .LINES(DC_LINES)) u_dc (
                .clk(clk), .rst_n(rst_n), .valid(m1_valid), .load(m1_load),
                .store(m1_store), .addr(m1_addr), .wdata(m1_wdata), .wstrb(m1_wstrb),
                .adv(m1_adv), .next_addr(ex2_addr), .stall(d_stall), .rdata(m2_rdata),
                .mreq(dm_req), .mwe(dm_we), .mline(dm_line), .maddr(dm_addr),
                .mwline(dm_wline), .mrvalid(dm_rvalid), .mrdata(dm_rdata), .mwack(dm_wack),
                .ev_access(dc_acc), .ev_miss(dc_miss), .ev_wb(dc_wb));
            assign dm_wdata = 32'h0;
            assign dm_wstrb = 4'h0;
        end else begin : g_wt
            dcache #(.AW(AW), .LINES(DC_LINES)) u_dc (
                .clk(clk), .rst_n(rst_n), .valid(m1_valid), .load(m1_load),
                .store(m1_store), .addr(m1_addr), .wdata(m1_wdata), .wstrb(m1_wstrb),
                .adv(m1_adv), .stall(d_stall), .rdata(m2_rdata),
                .mreq(dm_req), .mwe(dm_we), .mline(dm_line), .maddr(dm_addr),
                .mwdata(dm_wdata), .mwstrb(dm_wstrb), .mrvalid(dm_rvalid),
                .mrdata(dm_rdata), .mwack(dm_wack),
                .ev_access(dc_acc), .ev_miss(dc_miss));
            assign dm_wline = 128'h0;
            assign dc_wb    = 1'b0;
        end
        slow_mem #(.AW(AW), .LATENCY(LATENCY), .WRITABLE(1), .HEX(DMEM_HEX)) u_dmem (
            .clk(clk), .rst_n(rst_n), .req(dm_req), .we(dm_we), .line(dm_line),
            .addr(dm_addr), .wdata(dm_wdata), .wstrb(dm_wstrb), .wline(dm_wline), .busy(),
            .rvalid(dm_rvalid), .rdata(dm_rdata), .wack(dm_wack));

    end else begin : g_unc
        wire        im_req, im_rvalid;
        wire [31:0] im_addr, im_rdata;
        iport_unc #(.AW(AW)) u_ip (
            .clk(clk), .rst_n(rst_n), .pc(if1_pc), .adv(if1_adv),
            .redirect(redirect), .stall(i_stall), .instr(if2_instr),
            .mreq(im_req), .maddr(im_addr), .mrvalid(im_rvalid), .mrdata(im_rdata));
        slow_mem #(.AW(AW), .LATENCY(LATENCY), .WRITABLE(0), .HEX(IMEM_HEX)) u_imem (
            .clk(clk), .rst_n(rst_n), .req(im_req), .we(1'b0), .line(1'b0),
            .addr(im_addr), .wdata(32'h0), .wstrb(4'h0), .wline(128'h0), .busy(),
            .rvalid(im_rvalid), .rdata(im_rdata), .wack());

        wire        dm_req, dm_we, dm_rvalid, dm_wack;
        wire [31:0] dm_addr, dm_wdata, dm_rdata;
        wire [ 3:0] dm_wstrb;
        dport_unc #(.AW(AW)) u_dp (
            .clk(clk), .rst_n(rst_n), .valid(m1_valid), .load(m1_load),
            .store(m1_store), .addr(m1_addr), .wdata(m1_wdata), .wstrb(m1_wstrb),
            .adv(m1_adv), .stall(d_stall), .rdata(m2_rdata),
            .mreq(dm_req), .mwe(dm_we), .maddr(dm_addr), .mwdata(dm_wdata),
            .mwstrb(dm_wstrb), .mrvalid(dm_rvalid), .mrdata(dm_rdata), .mwack(dm_wack));
        slow_mem #(.AW(AW), .LATENCY(LATENCY), .WRITABLE(1), .HEX(DMEM_HEX)) u_dmem (
            .clk(clk), .rst_n(rst_n), .req(dm_req), .we(dm_we), .line(1'b0),
            .addr(dm_addr), .wdata(dm_wdata), .wstrb(dm_wstrb), .wline(128'h0), .busy(),
            .rvalid(dm_rvalid), .rdata(dm_rdata), .wack(dm_wack));
        assign ic_acc = if1_adv;  assign ic_miss = 1'b0;
        assign dc_acc = m1_valid && (m1_load || m1_store) && m1_adv;
        assign dc_miss = 1'b0;  assign dc_wb = 1'b0;
    end endgenerate

    // ---------------------------------------------------------------------
    // performance counters
    // ---------------------------------------------------------------------
    localparam NC = 13;
    reg  [31:0] cnt [0:NC-1];
    wire [NC-1:0] ev = { dc_wb,                 // 12 D-cache dirty write-backs
                         ev_taken && ev_ctrl,   // 11 taken branches/jumps
                         ev_d_stall,            // 10 D-side stall cycles
                         ev_i_stall,            //  9 I-side stall cycles
                         ev_lu_stall,           //  8 load-use stall cycles
                         dc_miss,               //  7
                         dc_acc,                //  6
                         ic_miss,               //  5
                         ic_acc,                //  4
                         ev_mispredict,         //  3
                         ev_ctrl,               //  2 branches + jumps resolved
                         ev_commit,             //  1 instructions retired
                         1'b1 };                //  0 cycles

    // events are registered first so the counters are off the core's
    // critical paths (counts lag the pipeline by one cycle)
    reg [NC-1:0] ev_q;
    always @(posedge clk) ev_q <= (rst_n && running) ? ev : {NC{1'b0}};

    integer k;
    always @(posedge clk) begin
        if (!rst_n || cnt_clear) begin
            for (k = 0; k < NC; k = k + 1) cnt[k] <= 32'h0;
        end else begin
            for (k = 0; k < NC; k = k + 1) if (ev_q[k]) cnt[k] <= cnt[k] + 32'd1;
        end
    end

    assign cnt_out = (cnt_sel < NC) ? cnt[cnt_sel] : 32'h0;

// ---------------------------------------------------------------------
    // debug / demo status
    // ---------------------------------------------------------------------
    assign dbg_pc         = if1_pc;
    assign dbg_running    = running;
    assign dbg_taken      = ev_taken;
    assign dbg_pred_taken = ev_pred_taken;
    assign dbg_ctrl       = ev_ctrl;
    assign dbg_mispredict = ev_mispredict;
    assign dbg_lu_stall   = ev_lu_stall;
    assign dbg_i_stall    = ev_i_stall;
    assign dbg_d_stall    = ev_d_stall;
    assign dbg_d_access   = dc_acc;
    assign dbg_d_miss     = dc_miss;
    assign dbg_i_miss     = ic_miss;
    assign dbg_st         = m1_valid && m1_store && m1_adv;
    assign dbg_st_addr    = m1_addr;
    assign dbg_st_data    = m1_wdata;
endmodule
