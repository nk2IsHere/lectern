import json,sys,re,html
for fn in sys.argv[1:]:
    try: d=json.load(open(fn))
    except Exception: print(fn,'BAD',open(fn).read()[:120]); continue
    if 'post_stream' not in d: print(fn,'NOPOSTS',str(d)[:150]); continue
    print('#####',d.get('id'),d.get('title'),'https://qa.fmod.com/t/'+d.get('slug','')+'/'+str(d.get('id')))
    for p in d['post_stream']['posts']:
        txt=html.unescape(re.sub(r'<[^>]+>',' ',p.get('cooked','')))
        txt=re.sub(r'\s+',' ',txt).strip()
        print(f"--[{p['post_number']}] {p['username']} ({p.get('name')}) {p['created_at'][:10]} staff={p.get('staff')} :: {txt[:900]}")
