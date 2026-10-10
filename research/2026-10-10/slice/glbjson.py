import json, struct, sys
def glbjson(path):
    b=open(path,'rb').read()
    magic,ver,length=struct.unpack_from('<4sII',b,0)
    clen,ctype=struct.unpack_from('<I4s',b,12)
    return json.loads(b[20:20+clen])
if __name__=='__main__':
    j=glbjson(sys.argv[1])
    mode=sys.argv[2] if len(sys.argv)>2 else 'summary'
    if mode=='summary':
        print('keys', list(j.keys()))
        print('nodes', len(j.get('nodes',[])), [n.get('name') for n in j.get('nodes',[])][:80])
        print('skins', [(s.get('name'), len(s['joints'])) for s in j.get('skins',[])])
        print('meshes', [(m.get('name'), len(m['primitives'])) for m in j.get('meshes',[])])
        print('animations', [(a.get('name'), len(a['channels'])) for a in j.get('animations',[])])
        print('extras', json.dumps(j.get('extras'))[:1500])
        for m in j.get('meshes',[]): print('mesh extras', json.dumps(m.get('extras'))[:800])
    else:
        print(json.dumps(j, indent=1)[:int(mode)])
