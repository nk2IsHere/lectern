import sys, os, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luac52 as L
for d in sys.argv[1:]:
    ok = bad = 0; dbg_src = dbg_up = dbg_line = 0; nfun = 0
    for p in sorted(glob.glob(os.path.join(d, '*.lua'))):
        data = open(p, 'rb').read()
        try:
            m = L.load_chunk(data)
        except Exception as e:
            bad += 1; print('FAIL', p, e); continue
        ok += 1
        fs = list(L.walk(m)); nfun += len(fs)
        if m.source: dbg_src += 1
        if any(f.upvalnames for f in fs): dbg_up += 1
        if any(f.lineinfo for f in fs): dbg_line += 1
    print(d, 'ok', ok, 'fail', bad, 'functions', nfun, 'with source name', dbg_src, 'with upvalnames', dbg_up, 'with lineinfo', dbg_line)
