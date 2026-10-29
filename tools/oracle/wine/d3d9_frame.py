#!/usr/bin/env python3
"""d3d9_frame.py <apitrace dump.txt> [frame] [--json] [--shaders] : one frame's draw list.

Reads the text of `apitrace dump --call-nos=yes --color=never <trace>` (a
D3D9 trace from the Wine oracle, tools/oracle/wine/README.md) and prints, for
frame N (0-based, counted by Present/PresentEx; default: the last complete
one), every draw in order with the state it ran under: render targets and
depth surface (as the texture they came from), viewport, vertex/pixel shader
(by the call number that created it), the textures bound per sampler, the
vertex declaration and the render states that differ from D3D9's defaults
(printed as changes from the previous draw). --shaders appends the
disassembly of every shader the frame uses.

Only reads the dump; no apitrace needed here. Example on the workstation:
  apitrace dump --call-nos=yes --color=never GameApp.trace > dump.txt
  python3 -I d3d9_frame.py dump.txt -1 > frame.txt
"""
import json
import re
import sys

CALL = re.compile(r"^\s*(\d+) (\w+)::(\w+)\((.*)\)(?: = (.*))?$", re.S)
START = re.compile(r"^\s*\d+ \w+::\w+\(")
ARG = re.compile(r"(\w+) = (&?\{[^}]*\}|[^,]+)")

# D3D9 defaults for the states worth showing (others print when set).
DEFAULTS = {
    "D3DRS_ZENABLE": "D3DZB_TRUE", "D3DRS_ZWRITEENABLE": "TRUE", "D3DRS_ZFUNC": "D3DCMP_LESSEQUAL",
    "D3DRS_ALPHABLENDENABLE": "FALSE", "D3DRS_SRCBLEND": "D3DBLEND_ONE", "D3DRS_DESTBLEND": "D3DBLEND_ZERO",
    "D3DRS_BLENDOP": "D3DBLENDOP_ADD", "D3DRS_CULLMODE": "D3DCULL_CCW", "D3DRS_ALPHATESTENABLE": "FALSE",
    "D3DRS_COLORWRITEENABLE": "15", "D3DRS_STENCILENABLE": "FALSE", "D3DRS_SRGBWRITEENABLE": "FALSE",
    "D3DRS_SEPARATEALPHABLENDENABLE": "FALSE", "D3DRS_SCISSORTESTENABLE": "FALSE",
}


def parse(path):
    """Calls as (no, interface, method, args, ret); a call's text may span
    lines (shader disassembly in pFunction), up to the next call."""
    def one(text):
        m = CALL.match(text.rstrip("\n"))
        if m:
            no, iface, method, args, ret = m.groups()
            # pFunction is the shader's disassembly: keep it whole.
            fn = re.search(r'pFunction = "(.*?)", pp', args, re.S)
            a = dict(ARG.findall(re.sub(r'pFunction = ".*?", pp', "pp", args, flags=re.S)))
            if fn:
                a["pFunction"] = fn.group(1)
            return int(no), iface, method, a, ret or ""
    buf = []
    with open(path, errors="replace") as f:
        for line in f:
            if START.match(line) and buf:
                c = one("".join(buf))
                if c:
                    yield c
                buf = []
            if buf or START.match(line):
                buf.append(line)
    if buf:
        c = one("".join(buf))
        if c:
            yield c


def main():
    argv = [a for a in sys.argv[1:] if not a.startswith("--")]
    as_json = "--json" in sys.argv
    shaders = "--shaders" in sys.argv
    path = argv[0]
    want = int(argv[1]) if len(argv) > 1 else -1

    calls = list(parse(path))
    presents = [i for i, c in enumerate(calls) if c[2] in ("Present", "PresentEx")]
    if not presents:
        sys.exit("no Present in the dump")
    idx = want if want >= 0 else len(presents) + want
    # State is tracked from the start of the trace, so the frame sees what
    # earlier frames left bound.
    end = presents[idx]
    start = presents[idx - 1] + 1 if idx > 0 else 0

    surf_of = {}      # surface -> "tex 0x… level n" / "rt 0x…"
    created = {}      # shader / decl pointer -> creating call number
    source = {}       # shader pointer -> its disassembly
    rt = {}
    ds = None
    vs = ps = decl = None
    tex = {}
    rs = {}
    vp = None
    draws = []
    for i, (no, iface, method, a, ret) in enumerate(calls[:end + 1]):
        if method == "GetSurfaceLevel":
            s = re.sub(r"^&", "", a.get("ppSurfaceLevel", ""))
            surf_of[s] = "tex %s L%s" % (a.get("this"), a.get("Level"))
        elif method in ("CreateVertexShader", "CreatePixelShader", "CreateVertexDeclaration"):
            out = [v for k, v in a.items() if k.startswith("pp")]
            if out:
                created[re.sub(r"^&", "", out[0])] = no
                if "pFunction" in a:
                    source[re.sub(r"^&", "", out[0])] = a["pFunction"]
        elif method == "SetRenderTarget":
            rt[a.get("RenderTargetIndex")] = a.get("pRenderTarget")
        elif method == "SetDepthStencilSurface":
            ds = a.get("pNewZStencil")
        elif method == "SetVertexShader":
            vs = a.get("pShader")
        elif method == "SetPixelShader":
            ps = a.get("pShader")
        elif method == "SetVertexDeclaration":
            decl = a.get("pDecl")
        elif method == "SetTexture":
            tex[a.get("Stage")] = a.get("pTexture")
        elif method == "SetRenderState":
            rs[a.get("State")] = a.get("Value")
        elif method == "SetViewport":
            vp = a.get("pViewport")
        elif method == "Clear" and i >= start:
            draws.append({"call": no, "op": "Clear", "args": {k: v for k, v in a.items() if k != "this"},
                          "rt": {k: surf_of.get(v, v) for k, v in rt.items() if v and v != "NULL"}})
        elif method.startswith("Draw") and i >= start:
            draws.append({
                "call": no, "op": method,
                "args": {k: v for k, v in a.items() if k != "this"},
                "rt": {k: surf_of.get(v, v) for k, v in sorted(rt.items()) if v and v != "NULL"},
                "depth": surf_of.get(ds, ds),
                "viewport": vp,
                "vs": "%s (created @%s)" % (vs, created.get(vs, "?")),
                "ps": "%s (created @%s)" % (ps, created.get(ps, "?")),
                "decl": "%s (created @%s)" % (decl, created.get(decl, "?")),
                "textures": {k: v for k, v in sorted(tex.items()) if v and v != "NULL"},
                "states": {k: v for k, v in sorted(rs.items()) if DEFAULTS.get(k) != v},
            })
    if as_json:
        json.dump({"frame": idx, "calls": [calls[start][0], calls[end][0]], "draws": draws}, sys.stdout, indent=1)
        return
    print("frame %d: calls %d-%d, %d draws/clears" % (idx, calls[start][0], calls[end][0], len(draws)))
    last = {}
    for n, d in enumerate(draws):
        args = " ".join("%s=%s" % kv for kv in d["args"].items() if kv[0] in (
            "PrimitiveType", "primCount", "PrimitiveCount", "NumVertices", "startIndex", "Flags", "Color"))
        print("%4d @%d %s %s" % (n, d["call"], d["op"], args))
        # Only what changed since the previous draw, to keep it readable.
        for k in ("rt", "depth", "viewport", "vs", "ps", "decl", "textures"):
            if k in d and d[k] != last.get(k):
                print("       %s: %s" % (k, d[k]))
                last[k] = d[k]
        if "states" in d:
            prev = last.get("states", {})
            diff = {k: v for k, v in d["states"].items() if prev.get(k) != v}
            diff.update({k: DEFAULTS.get(k, "(default)") for k in prev if k not in d["states"]})
            if diff:
                print("       states: %s" % diff)
            last["states"] = d["states"]
    if shaders:
        used = sorted({d[k].split()[0] for d in draws for k in ("vs", "ps") if k in d})
        for sh in used:
            print("\n== shader %s (created @%s)\n%s" % (sh, created.get(sh, "?"), source.get(sh, "(no disassembly)")))


if __name__ == "__main__":
    main()
