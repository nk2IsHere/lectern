"""Control-flow shape census for Lua 5.2 chunks, to size decompiler risk.
For every function: classify backward jumps (while-style unconditional JMP, repeat-style
conditional JMP, numeric/generic for), check that loop ranges nest properly, and that
no jump enters a loop body from outside. Parses only.

usage: python3 -I cfg_check.py [--flat] <dir>... --out <json>
"""
import sys, os, json
from collections import Counter
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "lua"))
import luac52 as L

TESTS = {"EQ", "LT", "LE", "TEST", "TESTSET"}


def jump_target(pc, ins):
    op, a, b, c, bx, sbx = L.dec(ins)
    return pc + 1 + sbx


def analyse(f, acc, path):
    code = f.code
    n = len(code)
    loops = []  # (head, tail, kind)
    jumps = []  # (pc, target, conditional)
    for pc, ins in enumerate(code):
        op = L.OPNAMES[ins & 0x3F]
        if op == "JMP":
            t = jump_target(pc, ins)
            cond = pc > 0 and L.OPNAMES[code[pc - 1] & 0x3F] in TESTS
            jumps.append((pc, t, cond))
            if t <= pc:
                if cond:
                    loops.append((t, pc, "repeat"))
                    acc["loop_repeat"] += 1
                else:
                    exits = any(j[1] == pc + 1 for j in jumps if t <= j[0] < pc)
                    kind = "while" if exits else "while_noexit"
                    loops.append((t, pc, kind))
                    acc["loop_" + kind] += 1
        elif op == "FORLOOP":
            t = jump_target(pc, ins)
            loops.append((t - 1, pc, "fornum"))  # FORPREP at t-1
            acc["loop_fornum"] += 1
        elif op == "TFORLOOP":
            t = jump_target(pc, ins)
            loops.append((t - 1, pc, "forin"))  # the generator JMP lands on TFORCALL
            acc["loop_forin"] += 1
    # nesting: loop ranges must be disjoint or nested
    for i in range(len(loops)):
        for j in range(i + 1, len(loops)):
            a0, a1, _ = loops[i]
            b0, b1, _ = loops[j]
            if a0 < b0 <= a1 < b1 or b0 < a0 <= b1 < a1:
                acc["loops_crossing"] += 1
                acc["crossing_samples"].append(path)
    # entering a loop body from outside (other than its head)
    for pc, t, cond in jumps:
        for h, tl, kind in loops:
            if h < t <= tl and not (h <= pc <= tl):
                if kind == "forin" and t == tl - 1:   # generic-for prep JMP lands on TFORCALL
                    continue
                if kind in ("while", "while_noexit") and t == h:
                    continue
                acc["jump_into_loop"] += 1
                acc["into_samples"].append(f"{path}@{pc}->{t} ({kind} {h}-{tl})")
    acc["funcs"] += 1
    acc["jumps"] += len(jumps)
    acc["cond_jumps"] += sum(1 for j in jumps if j[2])
    acc["jmp_close"] += sum(1 for pc, _, _ in jumps if (code[pc] >> 6) & 0xFF)


def main():
    args = sys.argv[1:]
    out = args[args.index("--out") + 1]
    flat = "--flat" in args
    dirs = [a for a in args[:args.index("--out")] if a != "--flat"]
    acc = Counter()
    acc["crossing_samples"] = []
    acc["into_samples"] = []
    for d in dirs:
        names = []
        if flat:
            names = [os.path.join(d, x) for x in sorted(os.listdir(d)) if x.endswith(".lua") and os.path.isfile(os.path.join(d, x))]
        else:
            for root, _, fs in os.walk(d):
                names += [os.path.join(root, x) for x in fs if x.endswith(".lua")]
        for p in names:
            m = L.load_chunk(open(p, "rb").read())
            for f in L.walk(m):
                analyse(f, acc, os.path.basename(p) + ":" + f.path)
    res = dict(acc)
    res["crossing_samples"] = acc["crossing_samples"][:20]
    res["into_samples"] = acc["into_samples"][:20]
    json.dump(res, open(out, "w"), indent=1)
    print({k: v for k, v in res.items() if not k.endswith("samples")})
    print("into samples:", res["into_samples"][:8])


if __name__ == "__main__":
    main()
