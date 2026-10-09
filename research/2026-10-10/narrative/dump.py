import sys, json
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms
SYM=None
def S(c):
    return SYM.get(c, '?%016x'%c)
def fmt(v, ind=0, maxlist=8):
    pad='  '*ind
    if isinstance(v, tuple) and len(v)==2 and v[0] in ('sym','handle'):
        return '%s(%s)'%(v[0], S(v[1]))
    if isinstance(v, tuple) and v[0]=='flags': return 'flags(0x%x)'%v[1]
    if isinstance(v, dict):
        if v.get('__type')=='PropertySet':
            lines=['PropertySet v%d flags=0x%x parents=[%s]'%(v['version'],v['flags'],', '.join(S(p) for p in v['parents']))]
            for k,tn,val in v['props']:
                lines.append(pad+'  - %s : %s = %s'%(S(k),tn,fmt(val,ind+2)))
            if 'embedded' in v: lines.append(pad+'  embedded: '+fmt(v['embedded'],ind+2))
            return '\n'.join(lines)
        items=[(k,x) for k,x in v.items() if k!='__type']
        return '{%s: '%v.get('__type','')+', '.join('%s=%s'%(k,fmt(x,ind+1)) for k,x in items)+'}'
    if isinstance(v, list):
        s=[fmt(x,ind+1) for x in v[:maxlist]]
        return '[%d: %s%s]'%(len(v), ', '.join(s), ' ...' if len(v)>maxlist else '')
    if isinstance(v,str): return repr(v[:80])
    if isinstance(v,float): return '%.4g'%v
    return str(v)
if __name__=='__main__':
    season=sys.argv[1]; SYM=syms.build(season)
    for p in sys.argv[2:]:
        st,v=meta.parse(p)
        print('==',p.split('/')[-1],'consumed',st.p,'of',len(st.b))
        print(fmt(v))
