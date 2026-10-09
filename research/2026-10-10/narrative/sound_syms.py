import sys, glob, collections, json
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta
from names import name as tname
sed=collections.Counter(); sen=collections.Counter(); amb=collections.Counter(); lang=collections.Counter()
def walk(o, ctx=None):
    if isinstance(o, dict):
        t=o.get('__type','')
        if t.startswith('SoundEventName<'):
            sen[(t, o['Baseclass_SoundEventNameBase']['mEventGuid'][1])]+=1
        for k,x in o.items(): walk(x, k)
    elif isinstance(o,(list,tuple)):
        if len(o)==3 and o[0]=='handleT':
            tn=tname(o[2])
            if tn=='SoundEventData': sed[o[1]]+=1
            if tn=='LanguageRes': lang[o[1]]+=1
        for x in o: walk(x, ctx)
for p in glob.glob('chores-ft/**/*.chore', recursive=True)+glob.glob('files/*.scene'):
    st,v=meta.parse(p); walk(v)
out={'SoundEventData_handles':['%016x'%k for k in sed], 'SoundEventName_guids':[[t,'%016x'%k] for (t,k) in sen], 'LanguageRes_handles':len(lang)}
json.dump(out, open('sound_symbols_ft.json','w'), indent=1)
print(len(sed),'SoundEventData handle names;',len(sen),'SoundEventName values;',len(lang),'LanguageRes handles')
print(list(sed.items())[:3], list(sen.items())[:5])
