`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// tb_soc8: runs one program (imem.hex / dmem.hex in the run directory) on
// soc8 and checks it against a built-in RV32I reference model (ISS).
//
// Every committed instruction is compared in lockstep with the ISS:
// PC, instruction, register write (rd, value) and store (addr, data, bytes).
// The program ends when it jumps to address 0 (return from main / start.S).
// Prints one "RESULT ..." line with PASS/FAIL and the performance counters.
////////////////////////////////////////////////////////////////////////////
module tb_soc8;
    parameter BP_EN    = 1;         // branch prediction: 1 = BTB on, 0 = always predict not-taken
    parameter MEM_MODE = 0;         // 0 = on-chip 1-cycle memory, 1 = L1 caches + slow memory, 2 = no cache + slow memory
    parameter LATENCY  = 25;        // cycles per slow main-memory access (MEM_MODE 1 and 2)
    parameter IC_LINES = 64;        // instruction cache size in lines
    parameter DC_LINES = 64;        // data cache size in lines
    parameter DC_WB    = 1;         // data cache policy: 1 = write-back, 0 = write-through
    parameter BTB_BITS = 6;         // BTB index bits: 2^6 = 64 entries
    parameter AW       = 14;        // address width: 2^14 = 16 KB per memory
    parameter MAXCYC   = 60000000;  // timeout: FAIL if the program has not ended by this cycle
    parameter SA_EN    = 0;         // 1 = include the systolic array accelerator

    localparam W = 1 << (AW - 2);

    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg rst_n = 1'b0;

    wire [31:0] cnt_out;
    wire        exception;

    soc8 #(
        .BP_EN(BP_EN), .BTB_BITS(BTB_BITS), .MEM_MODE(MEM_MODE), .LATENCY(LATENCY),
        .IC_LINES(IC_LINES), .DC_LINES(DC_LINES), .DC_WB(DC_WB), .AW(AW), .SA_EN(SA_EN),
        .IMEM_HEX("imem.hex"), .DMEM_HEX("dmem.hex")
    ) DUT (
        .clk(clk), .rst_n(rst_n), .cnt_clear(1'b0), .cnt_sel(4'd0), .cnt_out(cnt_out),
        .exception(exception),
        .dbg_pc(), .dbg_running(), .dbg_taken(), .dbg_pred_taken(), .dbg_ctrl(),
        .dbg_mispredict(), .dbg_lu_stall(), .dbg_i_stall(), .dbg_d_stall(),
        .dbg_d_access(), .dbg_d_miss(), .dbg_i_miss(),
        .dbg_st(), .dbg_st_addr(), .dbg_st_data()
    );

    // ---------------------------------------------------------------------
    // reference model (ISS)
    // ---------------------------------------------------------------------
    reg [31:0] IM [0:W-1];
    reg [31:0] DM [0:W-1];
    reg [31:0] X  [0:31];
    reg [31:0] PC;
    integer    icount;

    // results of one ISS step
    reg        s_we;   reg [4:0]  s_rd;   reg [31:0] s_val;
    reg        s_st;   reg [31:0] s_addr; reg [31:0] s_data; reg [3:0] s_strb;
    reg [31:0] s_npc;  reg [31:0] s_instr; reg s_ill;

    `include "iss.vh"

    // ---------------------------------------------------------------------
    // lockstep checking
    // ---------------------------------------------------------------------
    integer i, cyc, end_wait;
    reg     done;

    // ---------------------------------------------------------------------
    // coverage: which instructions committed, which forwarding paths and
    // load-use cases were used (one COVER line per run, before RESULT)
    // ---------------------------------------------------------------------
    localparam NI = 38;                         // 37 RV32I instructions + fence
    integer cov_i [0:NI-1];
    integer byp_ex2, byp_m1, byp_m2, byp_wb, fwd_ex2, fwd_wb, lu_ex1, lu_ex2, lu_m1, cov_ill;
    initial begin
        for (i = 0; i < NI; i = i + 1) cov_i[i] = 0;
        {byp_ex2, byp_m1, byp_m2, byp_wb, fwd_ex2, fwd_wb, lu_ex1, lu_ex2, lu_m1, cov_ill} = 0;
    end

    // instruction index: lui auipc jal jalr | beq bne blt bge bltu bgeu | lb lh lw lbu lhu |
    // sb sh sw | addi slti sltiu xori ori andi slli srli srai | add sub sll slt sltu xor srl sra or and | fence
    function integer iidx(input [31:0] w);
        reg [2:0] f3;
        begin
            f3 = w[14:12]; iidx = -1;
            case (w[6:0])
                7'b0110111: iidx = 0;
                7'b0010111: iidx = 1;
                7'b1101111: iidx = 2;
                7'b1100111: iidx = 3;
                7'b1100011: case (f3) 3'b000: iidx = 4; 3'b001: iidx = 5; 3'b100: iidx = 6;
                                      3'b101: iidx = 7; 3'b110: iidx = 8; 3'b111: iidx = 9; default: ; endcase
                7'b0000011: case (f3) 3'b000: iidx = 10; 3'b001: iidx = 11; 3'b010: iidx = 12;
                                      3'b100: iidx = 13; 3'b101: iidx = 14; default: ; endcase
                7'b0100011: case (f3) 3'b000: iidx = 15; 3'b001: iidx = 16; 3'b010: iidx = 17; default: ; endcase
                7'b0010011: case (f3) 3'b000: iidx = 18; 3'b010: iidx = 19; 3'b011: iidx = 20; 3'b100: iidx = 21;
                                      3'b110: iidx = 22; 3'b111: iidx = 23; 3'b001: iidx = 24;
                                      default: iidx = w[30] ? 26 : 25; endcase
                7'b0110011: case (f3) 3'b000: iidx = w[30] ? 28 : 27; 3'b001: iidx = 29; 3'b010: iidx = 30;
                                      3'b011: iidx = 31; 3'b100: iidx = 32; 3'b101: iidx = w[30] ? 34 : 33;
                                      3'b110: iidx = 35; default: iidx = 36; endcase
                7'b0001111: iidx = 37;
                default: ;
            endcase
        end
    endfunction

    reg [8*6-1:0] iname [0:NI-1];
    initial begin
        iname[0]="lui";   iname[1]="auipc"; iname[2]="jal";   iname[3]="jalr";
        iname[4]="beq";   iname[5]="bne";   iname[6]="blt";   iname[7]="bge";   iname[8]="bltu";  iname[9]="bgeu";
        iname[10]="lb";   iname[11]="lh";   iname[12]="lw";   iname[13]="lbu";  iname[14]="lhu";
        iname[15]="sb";   iname[16]="sh";   iname[17]="sw";
        iname[18]="addi"; iname[19]="slti"; iname[20]="sltiu";iname[21]="xori"; iname[22]="ori";   iname[23]="andi";
        iname[24]="slli"; iname[25]="srli"; iname[26]="srai";
        iname[27]="add";  iname[28]="sub";  iname[29]="sll";  iname[30]="slt";  iname[31]="sltu";
        iname[32]="xor";  iname[33]="srl";  iname[34]="sra";  iname[35]="or";   iname[36]="and";  iname[37]="fence";
    end

    // an instruction leaves ID into EX1 this cycle: count where its operands came from
    wire id_go = DUT.u_core.id_v && !DUT.u_core.lu_hazard && !DUT.u_core.redirect && !DUT.u_core.d_stall;
    always @(posedge clk) if (rst_n && DUT.u_core.running) begin
        if (DUT.u_core.c_valid) begin
            if (iidx(DUT.u_core.c_instr) >= 0) cov_i[iidx(DUT.u_core.c_instr)] = cov_i[iidx(DUT.u_core.c_instr)] + 1;
            else cov_ill = cov_ill + 1;
        end
        if (id_go && DUT.u_core.u_id.d_use1) begin
            if      (DUT.u_core.u_id.h1_ex2) byp_ex2 = byp_ex2 + 1;
            else if (DUT.u_core.u_id.h1_m1)  byp_m1  = byp_m1 + 1;
            else if (DUT.u_core.u_id.h1_m2 && !DUT.u_core.m2_ld) byp_m2 = byp_m2 + 1;
            else if (DUT.u_core.u_id.h1_wb && !DUT.u_core.u_id.h1_m2) byp_wb = byp_wb + 1;
        end
        if (id_go && DUT.u_core.u_id.d_use2) begin
            if      (DUT.u_core.u_id.h2_ex2) byp_ex2 = byp_ex2 + 1;
            else if (DUT.u_core.u_id.h2_m1)  byp_m1  = byp_m1 + 1;
            else if (DUT.u_core.u_id.h2_m2 && !DUT.u_core.m2_ld) byp_m2 = byp_m2 + 1;
            else if (DUT.u_core.u_id.h2_wb && !DUT.u_core.u_id.h2_m2) byp_wb = byp_wb + 1;
        end
        if (id_go) begin
            if (DUT.u_core.d_f1 == 2'b01) fwd_ex2 = fwd_ex2 + 1;
            if (DUT.u_core.d_f1 == 2'b10) fwd_wb  = fwd_wb + 1;
            if (DUT.u_core.d_f2 == 2'b01) fwd_ex2 = fwd_ex2 + 1;
            if (DUT.u_core.d_f2 == 2'b10) fwd_wb  = fwd_wb + 1;
        end
        if (DUT.u_core.lu_hazard && !DUT.u_core.d_stall && !DUT.u_core.redirect) begin
            if (DUT.u_core.u_id.dep_ex1) lu_ex1 = lu_ex1 + 1;
            else if (DUT.u_core.u_id.dep_ex2) lu_ex2 = lu_ex2 + 1;
            else if (DUT.u_core.u_id.dep_m1)  lu_m1  = lu_m1 + 1;
        end
    end

    task print_cover;
        integer k;
        begin
            $write("COVER");
            for (k = 0; k < NI; k = k + 1) $write(" %0s=%0d", iname[k], cov_i[k]);
            $write(" illegal=%0d byp_ex2=%0d byp_m1=%0d byp_m2=%0d byp_wb=%0d fwd_ex2=%0d fwd_wb=%0d lu_ex1=%0d lu_ex2=%0d lu_m1=%0d\n",
                   cov_ill, byp_ex2, byp_m1, byp_m2, byp_wb, fwd_ex2, fwd_wb, lu_ex1, lu_ex2, lu_m1);
        end
    endtask

    task finish_run; input pass; input [8*64-1:0] why;
        begin
            print_cover;
            $display("RESULT status=%0s cycles=%0d instret=%0d ctrl=%0d mispred=%0d taken=%0d ic_acc=%0d ic_miss=%0d dc_acc=%0d dc_miss=%0d dc_wb=%0d lu_stall=%0d i_stall=%0d d_stall=%0d a0=%0d exc=%0d why=%0s",
                pass ? "PASS" : "FAIL",
                DUT.cnt[0], icount, DUT.cnt[2], DUT.cnt[3], DUT.cnt[11],
                DUT.cnt[4], DUT.cnt[5], DUT.cnt[6], DUT.cnt[7], DUT.cnt[12],
                DUT.cnt[8], DUT.cnt[9], DUT.cnt[10], $signed(X[10]), exception, why);
            $finish;
        end
    endtask

    initial begin
        $readmemh("imem.hex", IM);
        $readmemh("dmem.hex", DM);
        for (i = 0; i < 32; i = i + 1) X[i] = 32'h0;
        PC = 32'h0; icount = 0; done = 0; cyc = 0; end_wait = 0;
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
    end

    // optional per-cycle pipeline trace (instantiate with .TRACE(1))
    parameter TRACE = 0;
    always @(posedge clk) if (TRACE && rst_n && DUT.u_core.running && cyc < 400)
        $display("%4d IF1 %h | IF2 %b %h | ID %b %h | EX1 %b %h | EX2 %b %h | M1 %b %h | M2 %b %h | WB %b %h | lu=%b is=%b ds=%b rd=%b f1=%b f2=%b",
            cyc, DUT.u_core.pc_if1,
            DUT.u_core.if2_v, DUT.u_core.if2_pc, DUT.u_core.id_v, DUT.u_core.id_pc,
            DUT.u_core.ex1_v, DUT.u_core.ex1_pc, DUT.u_core.ex2_v, DUT.u_core.ex2_pc,
            DUT.u_core.m1_v, DUT.u_core.m1_pc, DUT.u_core.m2_v, DUT.u_core.m2_pc,
            DUT.u_core.wb_v, DUT.u_core.wb_pc,
            DUT.u_core.lu_hazard, DUT.u_core.i_stall, DUT.u_core.d_stall, DUT.u_core.redirect,
            DUT.u_core.ex1_f1, DUT.u_core.ex1_f2);

    always @(posedge clk)
        if (end_wait != 0) begin
            end_wait = end_wait - 1;
            if (end_wait == 0) begin
                if (DUT.dbg_sa_user === 32'h00000BAD) finish_run(0, "sa_bad");   // program's own check
                finish_run(1, "end");
            end
        end

    always @(posedge clk) begin
        if (rst_n && !done) begin
            cyc = cyc + 1;
            if (cyc > MAXCYC) begin done = 1; finish_run(0, "timeout"); end

            if (DUT.u_core.c_valid) begin
                if (DUT.u_core.c_pc !== PC || DUT.u_core.c_instr !== IM[PC[AW-1:2]]) begin
                    $display("MISMATCH pc: dut pc=%h instr=%h  iss pc=%h instr=%h  (after %0d instr)",
                             DUT.u_core.c_pc, DUT.u_core.c_instr, PC, IM[PC[AW-1:2]], icount);
                    done = 1; finish_run(0, "pc");
                end else begin
                    mmio_load = DUT.u_core.c_wdata;
                    iss_step;
                    if (DUT.u_core.c_we !== s_we ||
                        (s_we && (DUT.u_core.c_rd !== s_rd || DUT.u_core.c_wdata !== s_val))) begin
                        $display("MISMATCH reg @pc=%h instr=%h: dut we=%b x%0d=%h  iss we=%b x%0d=%h",
                                 DUT.u_core.c_pc, s_instr, DUT.u_core.c_we, DUT.u_core.c_rd,
                                 DUT.u_core.c_wdata, s_we, s_rd, s_val);
                        done = 1; finish_run(0, "reg");
                    end else if (DUT.u_core.c_store !== s_st ||
                        (s_st && (DUT.u_core.c_addr[AW-1:2] !== s_addr[AW-1:2] ||
                                  DUT.u_core.c_sstrb !== s_strb ||
                                  DUT.u_core.c_sdata !== s_data))) begin
                        $display("MISMATCH store @pc=%h instr=%h: dut st=%b a=%h d=%h s=%b  iss st=%b a=%h d=%h s=%b",
                                 DUT.u_core.c_pc, s_instr, DUT.u_core.c_store, DUT.u_core.c_addr,
                                 DUT.u_core.c_sdata, DUT.u_core.c_sstrb, s_st, s_addr, s_data, s_strb);
                        done = 1; finish_run(0, "store");
                    end else if (PC == 32'h0) begin
                        done = 1; end_wait = 2;     // let the (registered) counters catch up
                    end
                end
            end
        end
    end
endmodule
