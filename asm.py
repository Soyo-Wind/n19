import sys

# [31:27] op (5b) | [26:22] dst (5b) | [21:17] srcA (5b) | [16:12] srcB (5b) / [16:0] imm17 (17b)
OPCODES = {
    "ADD": 0,      "SUB": 1,      "DIV": 2,      "MUL": 3,
    "MOD": 4,      "LSHIFT": 5,   "RSHIFT": 6,   "AND": 7,
    "OR": 8,       "NOT": 9,      "XOR": 10,     "JMP": 11,
    "IFEQ": 12,     "SETEXP": 13,  "ST": 14,      "LD": 15,
    "CALL": 16,    "RET": 17,     "FLUSHMEM": 18,"FLUSHCAC": 19,
    "POP": 20,     "PUSH": 21,    "CLI": 22,     "LD_IND": 23,
    "LDI": 24,     "MOV": 25,     "ST_ABS": 26,  "PEAK": 27,
    "STI": 28,     "HLT": 29,     "SWAP": 30,    "INC": 31,
}

# オペランド形式ごとの命令グループ
FMT_RRR    = {"ADD", "SUB", "DIV", "MUL", "MOD", "LSHIFT", "RSHIFT", "AND", "OR", "XOR"}
FMT_RR     = {"NOT", "MOV", "SWAP", "ST", "LD_IND"}
FMT_RR_IMM = {"IFEQ"}
FMT_R      = {"INC", "POP", "PUSH", "PEAK"}
FMT_R_IMM  = {"LDI", "LD", "ST_ABS"}
FMT_IMM    = {"JMP", "CALL", "SETEXP"}
FMT_NONE   = {"RET", "FLUSHMEM", "FLUSHCAC", "CLI", "STI", "HLT"}

def parse_reg(tok: str) -> int:
    t = tok.strip().strip("[]").lower()
    if t.startswith("c") and t[1:].isdigit():
        idx = int(t[1:])
        if 0 <= idx <= 31:
            return idx
    raise ValueError(f"Invalid cache register: {tok}")

def parse_imm(tok: str, labels: dict[str, int]) -> int:
    t = tok.strip().strip("[]")
    if t in labels:
        return labels[t] & 0x1FFFF
    return int(t, 0) & 0x1FFFF

def assemble(source: str) -> list[int]:
    lines = []
    labels: dict[str, int] = {}
    pc = 0

    # --- Pass 1: ラベル収集とトークン化 ---
    for raw in source.splitlines():
        line = raw.split(";", 1)[0].split("#", 1)[0].strip()
        if not line:
            continue

        if ":" in line:
            label, rest = line.split(":", 1)
            labels[label.strip()] = pc
            line = rest.strip()
            if not line:
                continue

        # カンマを空白に置換して分割
        tokens = line.replace(",", " ").split()
        cmd = tokens[0].upper()

        if cmd == ".ORG":
            pc = int(tokens[1], 0)
        else:
            lines.append((pc, cmd, tokens[1:]))
            pc += 1

    # --- Pass 2: 機械語（32bitワード）への変換 ---
    max_addr = max((addr for addr, _, _ in lines), default=-1)
    mem = [0] * (max_addr + 1)

    for addr, cmd, args in lines:
        if cmd == ".WORD":
            val_str = args[0]
            if val_str in labels:
                mem[addr] = labels[val_str] & 0xFFFFFFFF
            else:
                mem[addr] = int(val_str, 0) & 0xFFFFFFFF
            continue

        if cmd not in OPCODES:
            raise ValueError(f"Unknown instruction at 0x{addr:03X}: {cmd}")

        op = OPCODES[cmd] & 0x1F
        dst = srcA = srcB = imm = 0

        if cmd in FMT_RRR:
            dst, srcA, srcB = parse_reg(args[0]), parse_reg(args[1]), parse_reg(args[2])
            word = (op << 27) | (dst << 22) | (srcA << 17) | (srcB << 12)
        elif cmd in FMT_RR:
            dst, srcA = parse_reg(args[0]), parse_reg(args[1])
            word = (op << 27) | (dst << 22) | (srcA << 17)
        elif cmd in FMT_RR_IMM:
            dst = parse_reg(args[0])
            srcA = parse_reg(args[1])
            imm = parse_imm(args[2], labels)
            word = (op << 27) | (dst << 22) | (srcA << 17) | imm
        elif cmd in FMT_R:
            dst = parse_reg(args[0])
            word = (op << 27) | (dst << 22)
        elif cmd in FMT_R_IMM:
            dst = parse_reg(args[0])
            imm = parse_imm(args[1], labels)
            word = (op << 27) | (dst << 22) | imm
        elif cmd in FMT_IMM:
            imm = parse_imm(args[0], labels)
            word = (op << 27) | imm
        elif cmd in FMT_NONE:
            word = (op << 27)
        else:
            raise ValueError(f"Unhandled format for {cmd}")

        mem[addr] = word & 0xFFFFFFFF

    return mem

def write_hex(words: list[int], out_path: str = "prog.hex") -> None:
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        for w in words:
            f.write(f"{w:08X}\n")

if __name__ == "__main__":
    if len(sys.argv) >= 2:
        in_path = sys.argv[1]
        out_path = sys.argv[2] if len(sys.argv) >= 3 else "prog.hex"
        with open(in_path, "r", encoding="utf-8") as f:
            source = f.read()
    else:
        out_path = "prog.hex"
        source = """
        LDI c0, 15
        HLT
        """

    words = assemble(source)
    write_hex(words, out_path)
    print(f"Wrote {len(words)} words to {out_path}")
