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


