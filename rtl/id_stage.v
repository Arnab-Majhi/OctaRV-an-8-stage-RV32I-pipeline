    // older instructions, for bypass and hazards
    input             ex1_v,  input ex1_wr, input [4:0] ex1_rd, input ex1_ld,
    input             ex2_v,  input ex2_wr, input [4:0] ex2_rd, input ex2_ld, input [31:0] ex2_res,
    input             m1_v,   input m1_wr,  input [4:0] m1_rd,  input m1_ld,  input [31:0] m1_res,
    input             m2_v,   input m2_wr,  input [4:0] m2_rd,  input m2_ld,  input [31:0] m2_res,
    input             wb_v,   input wb_wr,  input [4:0] wb_rd,                input [31:0] wb_val,

    // ---- bypass: which older instruction writes rs1 / rs2 ---------------------
    wire h1_ex1 = ex1_v && ex1_wr && (ex1_rd == d_rs1);
    wire h1_ex2 = ex2_v && ex2_wr && (ex2_rd == d_rs1);
    wire h1_m1  = m1_v  && m1_wr  && (m1_rd  == d_rs1);
    wire h1_m2  = m2_v  && m2_wr  && (m2_rd  == d_rs1);
    wire h1_wb  = wb_v  && wb_wr  && (wb_rd  == d_rs1);
    wire h2_ex1 = ex1_v && ex1_wr && (ex1_rd == d_rs2);
    wire h2_ex2 = ex2_v && ex2_wr && (ex2_rd == d_rs2);
    wire h2_m1  = m1_v  && m1_wr  && (m1_rd  == d_rs2);
    wire h2_m2  = m2_v  && m2_wr  && (m2_rd  == d_rs2);
    wire h2_wb  = wb_v  && wb_wr  && (wb_rd  == d_rs2);

    // newest value wins: EX2 > MEM1 > MEM2 > WB > register file
    wire [31:0] d_byp1 = h1_ex2 ? ex2_res : h1_m1 ? m1_res : h1_m2 ? m2_res :
                         h1_wb  ? wb_val  : rf_r1;
    wire [31:0] d_byp2 = h2_ex2 ? ex2_res : h2_m1 ? m1_res : h2_m2 ? m2_res :
                         h2_wb  ? wb_val  : rf_r2;
