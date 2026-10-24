// RV32I opcode / funct3 definitions (shared by the 8-stage RTL)

localparam [6:0] OP_LUI    = 7'b0110111,
                 OP_AUIPC  = 7'b0010111,
                 OP_JAL    = 7'b1101111,
                 OP_JALR   = 7'b1100111,
                 OP_BRANCH = 7'b1100011,
                 OP_LOAD   = 7'b0000011,
                 OP_STORE  = 7'b0100011,
                 OP_OPIMM  = 7'b0010011,
                 OP_OP     = 7'b0110011,
                 OP_FENCE  = 7'b0001111;

// branches
localparam [2:0] F3_BEQ  = 3'b000, F3_BNE  = 3'b001,
                 F3_BLT  = 3'b100, F3_BGE  = 3'b101,
                 F3_BLTU = 3'b110, F3_BGEU = 3'b111;

// loads / stores
localparam [2:0] F3_LB  = 3'b000, F3_LH  = 3'b001, F3_LW = 3'b010,
                 F3_LBU = 3'b100, F3_LHU = 3'b101;
localparam [2:0] F3_SB  = 3'b000, F3_SH  = 3'b001, F3_SW = 3'b010;

// ALU
localparam [2:0] F3_ADD  = 3'b000, F3_SLL = 3'b001, F3_SLT = 3'b010,
                 F3_SLTU = 3'b011, F3_XOR = 3'b100, F3_SR  = 3'b101,
                 F3_OR   = 3'b110, F3_AND = 3'b111;
