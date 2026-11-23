"""mkruns.py <ws dir> > runs.json: branch_table.dart's runs list, ep201b's 29 runs and this folder's runs.txt, with
the event logs' paths under <ws dir>/<run>/ (port.jsonl, exe.jsonl); prints the copy list to stderr."""
import json, os, re, sys
W = sys.argv[1]
E = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B = os.path.join(os.path.dirname(E), 'ep201b')
def val(v):
    v = v.strip()
    if v in ('true', 'false'): return v == 'true'
    if re.fullmatch(r'-?\d+', v): return int(v)
    return v.strip('"\'')
out, copy = [], []
for r in json.load(open(os.path.join(B, 'branch_runs.json'))):
    out.append(dict(r, port=f"{W}/{r['name']}/port.jsonl", **({'exe': f"{W}/{r['name']}/exe.jsonl"} if 'exe' in r else {})))
    copy.append((r['port'], f"{r['name']}/port.jsonl"))
    if 'exe' in r: copy.append((r['exe'], f"{r['name']}/exe.jsonl"))
for line in open(os.path.join(E, 'runs.txt')):
    if line.startswith('#') or not line.strip(): continue
    rid, button, script, stop, bcmd, files, keys, mx = line.rstrip('\n').split('|')
    k = {}
    for m in re.finditer(r'LogicSet\(\s*(CRCToSymbol\("(\d+)"\)|"([^"]+)"|\'([^\']+)\')\s*,\s*([^)]+)\)', bcmd + ' ' + keys):
        name = '%016x' % int(m.group(2)) if m.group(2) else (m.group(3) or m.group(4))
        k[name] = val(m.group(5))
    out.append({'name': rid, 'keys': k, 'port': f'{W}/{rid}/port.jsonl', 'exe': f'{W}/{rid}/exe.jsonl'})
    copy.append((os.path.join(E, 'port', rid, 'events.jsonl'), f'{rid}/port.jsonl'))
    copy.append((os.path.join(E, 'oracle', rid, 'vm', 'ep201play_' + rid, 'events.jsonl'), f'{rid}/exe.jsonl'))
print(json.dumps(out, indent=1))
for a, b in copy: print(a, b, file=sys.stderr)
