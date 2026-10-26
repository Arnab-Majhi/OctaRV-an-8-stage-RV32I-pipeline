`timescale 1ns/1ps
////////////////////////////////////////////////////////////////////////////
// tb3: baseline run of the (fixed) 3-stage pipeline from RISCV_Three_Stage.
// The CPU is used unmodified; only the memories are 16 KB models with the
// same timing as the 3-stage memory.v (1-cycle synchronous read, byte writes,
// same-cycle read-after-write forwarding).
//
// Checking: every register-file write is compared with the reference model
// (the 3-stage has no commit bus, so stores are checked through later loads).
// The run ends when the reference model reaches the final jump to address 0.
////////////////////////////////////////////////////////////////////////////
module tb3;
    parameter AW     = 14;
    parameter MAXCYC = 60000000;
    localparam W = 1 << (AW - 2);

    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg reset = 1'b0;                        // active low, as in the 3-stage

    wire [31:0] inst_mem_read_data, inst_mem_address;
    wire [31:0] dmem_read_data, dmem_read_address, dmem_write_address, dmem_write_data;
    wire [ 3:0] dmem_write_byte;
    wire        dmem_read_ready, dmem_write_ready, exception;

    pipe DUT (
        .clk(clk), .reset(reset), .stall(1'b0), .exception(exception), .pc_out(),
        .inst_mem_is_valid(1'b1), .inst_mem_read_data(inst_mem_read_data),
        .inst_mem_address(inst_mem_address),
        .dmem_read_data_temp(dmem_read_data), .dmem_write_valid(1'b1), .dmem_read_valid(1'b1),
        .dmem_read_ready(dmem_read_ready), .dmem_read_address(dmem_read_address),
        .dmem_write_ready(dmem_write_ready), .dmem_write_address(dmem_write_address),
        .dmem_write_data(dmem_write_data), .dmem_write_byte(dmem_write_byte)
    );

    // ---- memories (same behaviour as RISCV_Three_Stage/modules/memory.v) ----
    reg [31:0] imem [0:W-1];
    reg [31:0] dmem [0:W-1];
    reg [31:0] instr_q, rdata_q;
    initial begin $readmemh("imem.hex", imem); $readmemh("dmem.hex", dmem); end

    always @(posedge clk) instr_q <= imem[inst_mem_address[AW-1:2]];
    assign inst_mem_read_data = instr_q;

    wire [AW-3:0] ri = dmem_read_address[AW-1:2];
    wire [AW-3:0] wi = dmem_write_address[AW-1:2];
    always @(posedge clk) begin
        if (dmem_write_ready) begin
            if (dmem_write_byte[0]) dmem[wi][ 7: 0] <= dmem_write_data[ 7: 0];
            if (dmem_write_byte[1]) dmem[wi][15: 8] <= dmem_write_data[15: 8];
            if (dmem_write_byte[2]) dmem[wi][23:16] <= dmem_write_data[23:16];
            if (dmem_write_byte[3]) dmem[wi][31:24] <= dmem_write_data[31:24];
        end
        if (dmem_read_ready) begin
            if (dmem_write_ready && ri == wi) begin
                rdata_q[ 7: 0] <= dmem_write_byte[0] ? dmem_write_data[ 7: 0] : dmem[ri][ 7: 0];
                rdata_q[15: 8] <= dmem_write_byte[1] ? dmem_write_data[15: 8] : dmem[ri][15: 8];
                rdata_q[23:16] <= dmem_write_byte[2] ? dmem_write_data[23:16] : dmem[ri][23:16];
                rdata_q[31:24] <= dmem_write_byte[3] ? dmem_write_data[31:24] : dmem[ri][31:24];
            end else
                rdata_q <= dmem[ri];
        end
    end
    assign dmem_read_data = rdata_q;

    // ---- reference model --------------------------------------------------
    reg [31:0] IM [0:W-1];
    reg [31:0] DM [0:W-1];
    reg [31:0] X  [0:31];
    reg [31:0] PC;
    integer    icount;
    reg        s_we;   reg [4:0]  s_rd;   reg [31:0] s_val;
    reg        s_st;   reg [31:0] s_addr; reg [31:0] s_data; reg [3:0] s_strb;
    reg [31:0] s_npc;  reg [31:0] s_instr; reg s_ill;

    `include "iss.vh"

    integer i, cyc, ncheck;
    reg done, ended;
    // known 3-stage quirk: the instruction at the reset address executes twice
    // after reset; the reference model repeats it once (not counted in instret)
    reg dup_pending;

    initial begin
        $readmemh("imem.hex", IM);
        $readmemh("dmem.hex", DM);
        for (i = 0; i < 32; i = i + 1) X[i] = 32'h0;
        PC = 0; icount = 0; done = 0; cyc = 0; ncheck = 0; dup_pending = 1;
        repeat (5) @(posedge clk);
        reset <= 1'b1;
    end

    wire        rf_we  = DUT.wb_alu_to_reg && !DUT.stall_read && !DUT.wb_squash &&
                         DUT.wb_dest_reg_sel != 5'd0;
    wire [31:0] rf_val = DUT.wb_mem_to_reg ? DUT.wb_read_data : DUT.wb_result;

    always @(posedge clk) begin
        if (reset && !done) begin
            cyc = cyc + 1;
            if (cyc > MAXCYC) begin
                $display("RESULT status=FAIL cycles=%0d instret=%0d a0=0 why=timeout", cyc, icount);
                done = 1; $finish;
            end
            if (rf_we) begin
                // advance the reference model to its next register write
                ended = 0;
                s_we = 0;
                while (!s_we && !ended) begin
                    iss_step;
                    if (dup_pending) begin PC = 32'h0; icount = icount - 1; dup_pending = 0; end
                    else if (PC == 32'h0) ended = 1;
                end
                if (ended && !s_we) begin
                    // reached the final jump: the 3-stage is already re-running
                    $display("RESULT status=PASS cycles=%0d instret=%0d checked=%0d a0=%0d why=end",
                             cyc, icount, ncheck, $signed(X[10]));
                    done = 1; $finish;
                end else if (DUT.wb_dest_reg_sel !== s_rd || rf_val !== s_val) begin
                    $display("MISMATCH reg after %0d instr (pc=%h instr=%h): dut x%0d=%h  iss x%0d=%h",
                             icount, PC - 4, s_instr, DUT.wb_dest_reg_sel, rf_val, s_rd, s_val);
                    $display("RESULT status=FAIL cycles=%0d instret=%0d a0=0 why=reg", cyc, icount);
                    done = 1; $finish;
                end else begin
                    ncheck = ncheck + 1;
                    if (ended) begin
                        $display("RESULT status=PASS cycles=%0d instret=%0d checked=%0d a0=%0d why=end",
                                 cyc, icount, ncheck, $signed(X[10]));
                        done = 1; $finish;
                    end
                end
            end
        end
    end
endmodule
