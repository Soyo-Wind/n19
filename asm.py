import sys

OPCODES = {
    "ADD": 0,      "SUB": 1,      "DIV": 2,      "MUL": 3,
    "MOD": 4,      "LSHIFT": 5,   "RSHIFT": 6,   "AND": 7,
    "OR": 8,       "NOT": 9,      "XOR": 10,     "JMP": 11,
    "IF0": 12,     "SETEXP": 13,  "SETMEM": 14,  "SETCAC": 15,
    "CALL": 16,    "RET": 17,     "FLUSHMEM": 18,"FLUSHCAC": 19,
    "POP": 20,     "PUSH": 21,    "CLI": 22,     "READMA": 23,
    "READMB": 24,  "READCA": 25,  "READCB": 26,  "PEAK": 27,
    "STI": 28,     "HLT": 29,     "SWAP": 30,    "ONE": 31
}

def emit_opcode(op_name: str):
    global pc
    mem[pc] = (OPCODES[op_name] << 27) & 0xFFFFFFFF
    pc += 1

def expand_literal_shift_add(val: int):
    """
    val (0..0xFFFFFFFF) を ra に生成する命令列を返す。
    (rb と stack を一時使用する)
    """
    val &= 0xFFFFFFFF
    if val == 0:
        return ["ONE", "SWAP", "ONE", "SUB"]  # ra = 1 - 1 = 0
    if val == 1:
        return ["ONE"]

    bits = bin(val)[2:]  # 例: 15 -> "1111"
    ops = ["ONE"]        # MSB は必ず 1 なので ra = 1 からスタート

    for b in bits[1:]:
        # ra = ra * 2 (ra を PUSH → SWAP で rb に → POP で ra に戻して ADD)
        ops += ["PUSH", "SWAP", "POP", "ADD"]
        if b == "1":
            # ra = ra + 1
            ops += ["PUSH", "ONE", "SWAP", "POP", "ADD"]

    return ops

def assemble(source: str) -> list[int]:
    lines = []
    labels = {}
    pc = 0

    # --- Pass 1: ラベルのアドレス収集とトークン化 ---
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

        tokens = line.split()
        cmd = tokens[0].upper()

        if cmd == ".ORG":
            pc = int(tokens[1], 0)
        elif cmd == "LITERAL":
            val = int(tokens[1], 0)  # 10進数(15)も16進数(0xF122B022)もOK
            # 方式A（小さい数向け）か方式B（32bitフル対応）を自動選択
            if 0 <= val <= 31:
                expanded = expand_literal_shift_add(val)
            else:
                expanded = expand_literal_pool(val)

            for eop in expanded:
                emit_opcode(eop)
            continue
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
        elif cmd in OPCODES:
            mem[addr] = (OPCODES[cmd] & 0x1F) << 27
        else:
            raise ValueError(f"Unknown instruction at {addr}: {cmd}")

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
        ; サンプルプログラム
        READMB
        ADD
        JMP

        .org 16
        const_1:
            .word 1
        const_loop:
            .word 0
        """

    words = assemble(source)
    write_hex(words, out_path)
    print(f"Wrote {len(words)} words to {out_path}")
