// RV32I reference model (ISS) shared by tb_soc8 and tb3.
// Expects IM, DM, X, PC, icount, AW and the s_* result variables in scope.
// The accelerator (0x0002_00xx) is not modelled: a load from it takes the value
// the hardware returned (the testbench sets mmio_load first), a store to it does
// not touch DM. Programs check the accelerator's results themselves.
    reg [31:0] mmio_load;

    function [31:0] sext; input [31:0] v; input integer bits;
        begin sext = (v << (32 - bits)); sext = $signed(sext) >>> (32 - bits); end
    endfunction

    task iss_step;
        reg [31:0] in, a, b, imm_i, imm_s, imm_b, imm_u, imm_j, ea, w, r;
        reg [6:0]  op; reg [2:0] f3; reg [4:0] rd, rs1, rs2; reg f7b5;
        begin
            in   = IM[PC[AW-1:2]];
            op   = in[6:0];  f3 = in[14:12]; rd = in[11:7];
            rs1  = in[19:15]; rs2 = in[24:20]; f7b5 = in[30];
            a    = X[rs1];  b = X[rs2];
            imm_i = sext({20'h0, in[31:20]}, 12);
            imm_s = sext({20'h0, in[31:25], in[11:7]}, 12);
            imm_b = sext({19'h0, in[31], in[7], in[30:25], in[11:8], 1'b0}, 13);
            imm_u = {in[31:12], 12'h0};
            imm_j = sext({11'h0, in[31], in[19:12], in[20], in[30:21], 1'b0}, 21);

            s_instr = in; s_we = 1'b0; s_rd = rd; s_val = 32'h0;
            s_st = 1'b0; s_addr = 32'h0; s_data = 32'h0; s_strb = 4'h0;
            s_npc = PC + 4; s_ill = 1'b0;

            case (op)
                7'b0110111: begin s_we = 1; s_val = imm_u; end                          // LUI
                7'b0010111: begin s_we = 1; s_val = PC + imm_u; end                     // AUIPC
                7'b1101111: begin s_we = 1; s_val = PC + 4; s_npc = PC + imm_j; end     // JAL
                7'b1100111: begin s_we = 1; s_val = PC + 4; s_npc = (a + imm_i) & ~32'h1; end
                7'b1100011: begin                                                       // BRANCH
                    case (f3)
                        3'b000: if (a == b) s_npc = PC + imm_b;
                        3'b001: if (a != b) s_npc = PC + imm_b;
                        3'b100: if ($signed(a) <  $signed(b)) s_npc = PC + imm_b;
                        3'b101: if ($signed(a) >= $signed(b)) s_npc = PC + imm_b;
                        3'b110: if (a <  b) s_npc = PC + imm_b;
                        3'b111: if (a >= b) s_npc = PC + imm_b;
                        default: s_ill = 1;
                    endcase
                end
                7'b0000011: begin                                                       // LOAD
                    ea = a + imm_i;  w = DM[ea[AW-1:2]];
                    r  = w >> {ea[1:0], 3'b000};
                    s_we = 1;
                    case (f3)
                        3'b000: s_val = sext(r & 32'hFF, 8);                            //LB
                        3'b001: s_val = sext((ea[1] ? w[31:16] : w[15:0]), 16);         //LH
                        3'b010: s_val = w;                                              //LW
                        3'b100: s_val = r & 32'hFF;                                     //LBU
                        3'b101: s_val = ea[1] ? {16'h0, w[31:16]} : {16'h0, w[15:0]};   //LHU
                        default: begin s_we = 0; s_ill = 1; end
                    endcase
                    if (ea[31:8] == 24'h000200) s_val = mmio_load;
                end
                7'b0100011: begin                                                       // STORE
                    ea = a + imm_s;  s_st = 1; s_addr = ea;
                    case (f3)
                        3'b000: begin s_data = {4{b[7:0]}};  s_strb = 4'b0001 << ea[1:0]; end
                        3'b001: begin s_data = {2{b[15:0]}}; s_strb = ea[1] ? 4'b1100 : 4'b0011; end
                        default:begin s_data = b;            s_strb = 4'b1111; end
                    endcase
                    w = DM[ea[AW-1:2]];
                    if (s_strb[0]) w[ 7: 0] = s_data[ 7: 0];
                    if (s_strb[1]) w[15: 8] = s_data[15: 8];
                    if (s_strb[2]) w[23:16] = s_data[23:16];
                    if (s_strb[3]) w[31:24] = s_data[31:24];
                    if (ea[31:8] != 24'h000200) DM[ea[AW-1:2]] = w;
                end
                7'b0010011, 7'b0110011: begin                                           // OP-IMM / OP
                    s_we = 1;
                    if (op == 7'b0010011) b = imm_i;
                    case (f3)
                        3'b000: s_val = (op == 7'b0110011 && f7b5) ? a - b : a + b;
                        3'b001: s_val = a << b[4:0];
                        3'b010: s_val = ($signed(a) < $signed(b)) ? 1 : 0;
                        3'b011: s_val = (a < b) ? 1 : 0;
                        3'b100: s_val = a ^ b;
                        // (separate statements: inside ?: the signed shift would
                        //  be evaluated as unsigned, i.e. as a logical shift)
                        3'b101: if (f7b5) s_val = $signed(a) >>> b[4:0];
                                else      s_val = a >> b[4:0];
                        3'b110: s_val = a | b;
                        3'b111: s_val = a & b;
                    endcase
                end
                7'b0001111: ;                                                           // FENCE
                default: s_ill = 1;
            endcase

            if (rd == 5'd0) s_we = 1'b0;
            if (s_we) X[rd] = s_val;
            PC = s_npc;
            icount = icount + 1;
        end
    endtask

//Everything added 