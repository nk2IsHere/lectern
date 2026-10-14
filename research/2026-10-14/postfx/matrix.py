import re,sys
cur=None; data={}
for ln in open('/Volumes/external/mcsm-data/research/2026-10-14/postfx/census_full.txt'):
    if ln.startswith('=='): cur=ln.split()[1].replace('.scene','').replace('adv_',''); data[cur]={}; continue
    m=re.match(r'\s+(.{40}) (\S+(?: \S+)*?)\s+(\S+)$', ln.rstrip())
    if m: data[cur][m.group(1).strip()]=(m.group(2), m.group(3))
keys=['After Effects Enabled','FX Color Enabled','FX Color Tint','FX Color Opacity','FX Levels Enabled','FX Levels Black Point','FX Levels White Point','FX Levels Intensity',
'FX Tonemap Enabled','FX Tonemap Type','FX Tonemap Intensity','FX Tonemap Black Point','FX Tonemap White Point','FX Tonemap Filmic Pivot','FX Tonemap Filmic Shoulder Intensity','FX Tonemap Filmic Toe Intensity','FX Tonemap Filmic Sign','FX Tonemap DOF Enabled',
'FX Tonemap RGB Enabled','FX Tonemap RGB Black Points','FX Tonemap RGB White Points','FX Tonemap RGB Pivots','FX Tonemap RGB Shoulder Intensities','FX Tonemap RGB Toe Intensities','FX Tonemap RGB Signs','FX Tonemap RGB DOF Enabled',
'FX Vignette Tint Enabled','FX Vignette Tint','FX Vignette Falloff','FX Vignette Center','FX Vignette Corners','FX Vignette DOF Enabled',
'FX DOF Enabled','FX DOF Near','FX DOF Far','FX DOF Near Falloff','FX DOF Far Falloff','FX DOF Near Max','FX DOF Far Max','FX Bloom Threshold','FX Bloom Intensity','FX Brush Outline Enable','FX Brush DOF Enable','FX Ambient Occlusion Enabled','FX Sharp Shadows Enabled','FX anti-aliasing','Glow Clear Color','LightEnv Background Color','Shadow Color','Ambient Color','HDR lightmaps Enabled','Specular Multiplier Enabled','Frame Buffer Scale Override']
for k in keys:
    vals={s:data[s].get(k,('-','-')) for s in data}
    allsame=len(set(v[0] for v in vals.values()))==1
    print('%-38s'%k, ('ALL '+vals['forestTreehouse'][0]+' ('+vals['forestTreehouse'][1]+')') if allsame else '')
    if not allsame:
        for s,v in vals.items(): print('     %-24s %s%s'%(s,v[0],'' if v[1].startswith('module') or v[1]=='scene.prop' else ' *'))
