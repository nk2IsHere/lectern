import sys, struct, collections
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms
season=sys.argv[1]; SYM=syms.build(season)
st,v=meta.parse(sys.argv[2])
print('consumed',st.p,'of',len(st.b),'debug section',len(st.debug))
res=v['mLanguageResources']; print('entries',len(res))
print('owner',v['Baseclass_UID::Owner'],'gen',v['Baseclass_UID::Generator'],'flags',v['mFlags'],'projectID',v['mProjectID'],'expanded',v['mExpandedIDRanges'])
reg=v['mRegistry']; print('registry flags', [(SYM.get(k[1],hex(k[1])),i) for k,i in reg['mFlagIndexMap']][:20])
# debug section strings
d=st.debug; p=0; strs=[]
while p+4<=len(d):
    n=struct.unpack_from('<I',d,p)[0]; p+=4; strs.append(d[p:p+n].decode('latin-1')); p+=n
print('debug strings',len(strs),'consumed',p,'of',len(d))
trip=[strs[i:i+3] for i in range(0,3*len(res),3)]
print('debug triplet examples', trip[:3])
c=collections.Counter()
for (k,r),t in list(zip(res,trip))[:6]:
    vd=r['mhVoiceData'][1]; an=r['mhAnimation'][1]
    print('key',k,'mID',r['mID'],'alias',r['mIDAlias'],'resName',SYM.get(r['mResName'][1],hex(r['mResName'][1])),'voice',SYM.get(vd,hex(vd)),'anim',SYM.get(an,hex(an)),'len',r['mLengthOverride'],'rec',r['mRecordingStatus']['mVal'],'flags',hex(r['mFlags'][1]),
          'nLocal',len(r['mLocalData']), 'prefixLen',len(r['mResolvedLocalData']['mPrefix']), 'textLen',len(r['mResolvedLocalData']['mText']), 'localflags', r['mResolvedLocalData']['mLocalInfo']['mFlags'])
    print('    debug:', t)
voice=sum(1 for k,r in res if r['mhVoiceData'][1]); anim=sum(1 for k,r in res if r['mhAnimation'][1])
print('with voice handle',voice,'with anim handle',anim)
# check mapping: voice handle == crc64(debug voice name)?
from names import crc64
m=sum(1 for (k,r),t in zip(res,trip) if t[2] and crc64(t[2])==r['mhVoiceData'][1]); print('voice handle == crc64(debug voice string):',m)
m=sum(1 for (k,r),t in zip(res,trip) if t[1] and crc64(t[1])==r['mhAnimation'][1]); print('anim handle == crc64(debug anim string):',m)
m=sum(1 for (k,r),t in zip(res,trip) if t[0] and crc64(t[0])==r['mResName'][1]); print('resName == crc64(debug res string):',m)
m=sum(1 for k,r in res if k==r['mID']); print('map key == mID:',m)
print('flags hist',collections.Counter(r['mFlags'][1] for k,r in res).most_common(8))
print('prefix examples', collections.Counter(r['mResolvedLocalData']['mPrefix'] for k,r in res).most_common(12))
print('voice files resolved', sum(1 for k,r in res if SYM.get(r['mhVoiceData'][1],'').startswith('file:')))
print('anim files resolved', sum(1 for k,r in res if SYM.get(r['mhAnimation'][1],'').startswith('file:')))
