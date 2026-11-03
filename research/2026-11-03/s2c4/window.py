# window.py <oracle events> <port events> <from> <to> [kinds,...]: both logs'
# events in a window of seconds after the intro chore's start.
import json, sys
A = "env_orderHallTreasureRoom_intro_cs_Enter_1.chore"
kinds = sys.argv[5].split(',') if len(sys.argv) > 5 else ['chore_start', 'chore_end', 'line_start', 'line_end', 'choice', 'click', 'choices_shown']
lo, hi = float(sys.argv[3]), float(sys.argv[4])
for label, path in (('EXE', sys.argv[1]), ('PORT', sys.argv[2])):
    es = [json.loads(l) for l in open(path) if l.strip()]
    a = next(e for e in es if e.get('type') == 'chore_start' and str(e.get('file', '')).lower() == A.lower())
    print(label)
    for e in es:
        t = (e['frame'] - a['frame']) / 30 if 'frame' in a else e['t'] - a['t']
        if lo < t < hi and e.get('type') in kinds:
            name = e.get('file') or e.get('langres') or e.get('id') or e.get('event') or e.get('guid') or ''
            print('  %.3f f%d %s %s %s' % (t, round(t * 30), e['type'], name, e.get('how', e.get('index', e.get('pick', '')))))
