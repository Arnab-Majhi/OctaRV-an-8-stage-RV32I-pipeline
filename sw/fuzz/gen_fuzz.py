#!/usr/bin/env python3
"""gen_fuzz.py: random RV32I test programs for the lockstep testbench.

Every program:
  * loads random 32-bit values into all registers (s0 = x8 is the data base, 0x10000),
  * runs LENGTH random instructions: all RV32I computational instructions, loads and
    stores of every size inside a 2 KB data area (filled with random words), forward
    branches and jumps only (so it always terminates), and an indirect jump (jalr)
    whose target is made with jal (so --no-auipc programs also run on the 3-stage),
  * folds every register into a0 (checksum) and jumps to address 0 (= end of test).

The testbench compares every committed instruction with the reference model, so the
programs need no expected values of their own.

  --dense       most source registers are one of the last 3 destinations, so almost
                every instruction depends on a result that is still in the pipeline
  --no-auipc    no auipc and no la (the 3-stage has no auipc)

usage: gen_fuzz.py --out DIR --count N [--seed S] [--length L] [--dense] [--no-auipc]
"""
import argparse
import os
import random

POOL = [r for r in range(1, 32) if r != 8]            # x8 = s0 = data base, never written
BRANCHES = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]
ALU_R = ["add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra", "or", "and"]
ALU_I = ["addi", "slti", "sltiu", "xori", "ori", "andi"]
SHIFT_I = ["slli", "srli", "srai"]
LOADS = [("lb", 1), ("lh", 2), ("lw", 4), ("lbu", 1), ("lhu", 2)]
STORES = [("sb", 1), ("sh", 2), ("sw", 4)]
DATA_BYTES = 2048                                       # offsets 0..2047 fit a 12-bit immediate


class Gen:
    def __init__(self, rng, dense, no_auipc):
        self.rng, self.dense, self.no_auipc = rng, dense, no_auipc
        self.lines, self.recent, self.pending, self.nlabel = [], [], [], 0

    # ---- registers ------------------------------------------------------------
    def src(self):
        if self.dense and self.recent and self.rng.random() < 0.8:
            return self.rng.choice(self.recent[-3:])
        return self.rng.choice([0] + POOL) if self.rng.random() < 0.05 else self.rng.choice(POOL)

    def dst(self):
        return 0 if self.rng.random() < 0.04 else self.rng.choice(POOL)   # x0 writes must be ignored

    def wrote(self, rd):
        if rd:
            self.recent.append(rd)

    def imm12(self):
        r = self.rng.random()
        if r < 0.1:
            return self.rng.choice([-2048, 2047, -1, 0, 1])
        return self.rng.randint(-2048, 2047)

    # ---- output -----------------------------------------------------------------
    def label(self):
        self.nlabel += 1
        return f"L{self.nlabel}"

    def emit(self, text):
        self.lines.append("    " + text)
        # forward labels whose countdown reached 0 are placed after this instruction
        still = []
        for count, name in self.pending:
            if count <= 1:
                self.lines.append(f"{name}:")
            else:
                still.append((count - 1, name))
        self.pending = still

    def forward(self):
        name = self.label()
        self.pending.append((self.rng.randint(1, 4), name))   # skip 0..3 instructions
        return name

    # ---- one random instruction (or a short group) -------------------------------------
    def one(self):
        r = self.rng.choices(
            ["alu_r", "alu_i", "shift_i", "upper", "load", "store", "branch", "jal", "jalr", "fence"],
            weights=[18, 16, 5, 4, 15, 12, 12, 4, 3, 1])[0]
        if r == "alu_r":
            rd = self.dst(); self.emit(f"{self.rng.choice(ALU_R)} x{rd}, x{self.src()}, x{self.src()}"); self.wrote(rd)
        elif r == "alu_i":
            rd = self.dst(); self.emit(f"{self.rng.choice(ALU_I)} x{rd}, x{self.src()}, {self.imm12()}"); self.wrote(rd)
        elif r == "shift_i":
            rd = self.dst(); self.emit(f"{self.rng.choice(SHIFT_I)} x{rd}, x{self.src()}, {self.rng.randint(0, 31)}"); self.wrote(rd)
        elif r == "upper":
            rd = self.dst()
            op = "lui" if (self.no_auipc or self.rng.random() < 0.5) else "auipc"
            self.emit(f"{op} x{rd}, {self.rng.randint(0, 0xFFFFF)}"); self.wrote(rd)
        elif r == "load":
            op, size = self.rng.choice(LOADS)
            rd = self.dst(); off = self.rng.randrange(0, DATA_BYTES, size)
            self.emit(f"{op} x{rd}, {off}(s0)"); self.wrote(rd)
        elif r == "store":
            op, size = self.rng.choice(STORES)
            off = self.rng.randrange(0, DATA_BYTES, size)
            self.emit(f"{op} x{self.src()}, {off}(s0)")
        elif r == "branch":
            self.emit(f"{self.rng.choice(BRANCHES)} x{self.src()}, x{self.src()}, {self.forward()}")
        elif r == "jal":
            rd = self.dst(); self.emit(f"jal x{rd}, {self.forward()}"); self.wrote(rd)
        elif r == "jalr":
            # jal rX, L ; L: jalr rd, 8(rX) ; <skipped> : target = L + 8
            # The jalr must only be reached through the jal (otherwise rX is a random value
            # and the jump goes anywhere), so no forward label may land on L or on the jalr:
            # both lines are written without counting down the pending labels.
            rx = self.rng.choice(POOL); rd = self.dst(); name = self.label()
            self.lines.append(f"    jal x{rx}, {name}"); self.wrote(rx)
            self.lines.append(f"{name}:")
            self.lines.append(f"    jalr x{rd}, 8(x{rx})"); self.wrote(rd)
            self.emit(f"addi x{self.dst()}, x{self.src()}, 1    # skipped by the jalr")
        else:
            self.emit("fence")

    def program(self, length):
        self.lines += ["    .section .text.start", "    .globl _start", "_start:",
                       "    lui   s0, 0x10                # s0 = 0x10000 = data base"]
        for r in POOL:
            self.lines.append(f"    li    x{r}, {self.rng.randint(-2**31, 2**31 - 1)}")
        for _ in range(length):
            self.one()
        while self.pending:                                    # place the remaining labels
            self.emit("nop")
        self.lines.append("    # checksum of every register into a0")
        self.lines.append("    li    a0, 0")
        for r in POOL:
            if r != 10:
                self.lines.append(f"    xor   a0, a0, x{r}")
        self.lines.append("    jalr  x0, 0(x0)              # jump to 0 = end of test")
        self.lines += ["", "    .section .data", "data:"]
        for i in range(0, DATA_BYTES // 4, 8):
            words = ", ".join(f"0x{self.rng.getrandbits(32):08x}" for _ in range(8))
            self.lines.append(f"    .word {words}")
        return "\n".join(self.lines) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", required=True, help="output folder for the .S files")
    ap.add_argument("--count", type=int, default=10)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--length", type=int, default=300, help="random instructions per program")
    ap.add_argument("--dense", action="store_true", help="dense data dependencies")
    ap.add_argument("--no-auipc", action="store_true", help="no auipc (programs for the 3-stage)")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    tag = ("d" if a.dense else "f") + ("n" if a.no_auipc else "")
    for i in range(a.count):
        seed = a.seed * 100000 + i
        g = Gen(random.Random(seed), a.dense, a.no_auipc)
        name = f"fz{tag}_{a.seed}_{i:04d}"
        with open(os.path.join(a.out, name + ".S"), "w", newline="\n") as f:
            f.write(f"# random program {name} (seed {seed}, dense={a.dense}, no_auipc={a.no_auipc})\n")
            f.write(g.program(a.length))
    print(f"{a.count} programs written to {a.out}")


if __name__ == "__main__":
    main()
