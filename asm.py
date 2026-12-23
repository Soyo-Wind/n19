import sys

OPCODES = {
    "ADD": 0,      "SUB": 1,      "DIV": 2,      "MUL": 3,
    "MOD": 4,      "LSHIFT": 5,   "RSHIFT": 6,   "AND": 7,
    "OR": 8,       "NOT": 9,      "XOR": 10,     "JMP": 11,
    "IF0": 12,     "SETEXP": 13,  "SETMEM": 14,  "SETCAC": 15,
    "CALL": 16,    "RET": 17,     "FLUSHMEM": 18,"FLUSHCAC": 19,
    "POP": 20,     "PUSH": 21,    "CLI": 22,     "READMA": 23,
    "READMB": 24,  "READCA": 25,  "READCB": 26,  "PEAK": 27,
    "STI": 28,     "HLT": 29,     "SWAP": 30,    "INC": 31
}

POOL_BASE = 0x300

def expand_literal_shift_add(val: int) -> list[str]:
    """
    INC を使って val (0..0xFFFFFFFF) を ra に生成する。
    (rb と stack を一時使用)
    """
    val &= 0xFFFFFFFF
    zero_ops = ["PUSH", "SWAP", "POP", "SUB"]

    if val == 0:
        return zero_ops
    if val == 1:
        return zero_ops + ["INC"]

    bits = bin(val)[2:]
    ops = zero_ops + ["INC"]  # MSB は必ず 1 なので ra = 1 からスタート

    for b in bits[1:]:
        ops += ["PUSH", "SWAP", "POP", "ADD"]
        if b == "1":
            ops.append("INC")

    return ops

def expand_pool_load(addr: int) -> list[str]:
    """プール上のアドレス addr から READMA で値を ra にロードする命令列"""
    return expand_literal_shift_add(addr) + ["SWAP", "READMA"]

def assemble(source: str) -> list[int]:
    lines = []
    labels = {}
    literal_pool: dict[str, int] = {}  # token(数値文字列 or ラベル名) -> pool_addr
    next_pool_addr = POOL_BASE
    pc = 0

    def get_pool_addr(key: str) -> int:
        nonlocal next_pool_addr
        if key not in literal_pool:
            literal_pool[key] = next_pool_addr
            next_pool_addr += 1
        return literal_pool[key]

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
            val_str = tokens[1]
            # 数値リテラルで 0..31 なら Shift&Add 直接展開
            # それ以外（大きな数値やラベル名）はリテラルプール経由
            try:
                val = int(val_str, 0)
                is_small_imm = (0 <= val <= 31)
            except ValueError:
                val = None
                is_small_imm = False

            if is_small_imm:
                expanded = expand_literal_shift_add(val)
            else:
                addr = get_pool_addr(val_str)
                expanded = expand_pool_load(addr)

            for eop in expanded:
                lines.append((pc, eop, []))
                pc += 1
        else:
            lines.append((pc, cmd, tokens[1:]))
            pc += 1

    # --- Pass 2: 機械語（32bitワード）への変換 ---
    max_code_addr = max((addr for addr, _, _ in lines), default=-1)
    max_pool_addr = max(literal_pool.values(), default=-1)
    max_addr = max(max_code_addr, max_pool_addr)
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

    # リテラルプールの値を解決して書き込む（ラベル名にも対応）
    for key, paddr in literal_pool.items():
        if key in labels:
            mem[paddr] = labels[key] & 0xFFFFFFFF
        else:
            mem[paddr] = int(key, 0) & 0xFFFFFFFF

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
        LITERAL 15
        HLT
        """

    words = assemble(source)
    write_hex(words, out_path)
    print(f"Wrote {len(words)} words to {out_path}")
