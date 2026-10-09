import sys, json
scan = json.load(open(sys.argv[1]))
for name in sys.argv[2:]:
    defs = [(f, d['write_kinds'].get(name)) for f, d in scan.items() if name in d['writes']]
    fdefs = [(f, d['func_defs'][name]) for f, d in scan.items() if name in d['func_defs']]
    print(name, 'writes:', defs, 'funcdefs:', fdefs)
