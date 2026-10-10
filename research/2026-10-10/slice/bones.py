import sys, json, itertools; sys.path.insert(0, sys.argv[1])
from crc import crc64
sk=json.load(open('/Volumes/external/mcsm-data/converted/s1/skeletons/skM1_jesse.json'))['joints']
hs={j['name']:i for i,j in enumerate(sk)}
bases=['root','pelvis','hip','hips','spine','spine1','spine2','spine3','spine4','chest','neck','head','eye','eyes','jaw','shoulder','clavicle','arm','upperarm','forearm','elbow','wrist','hand','palm','finger','thumb','index','leg','thigh','knee','calf','shin','ankle','foot','toe','ball','prop','weapon','sword','item','attach','hold','grip','mouth','brow','lid','eyelid','pupil','tail','hair','head_end','cog','body','torso','belly','skull','ear','nose','lowerarm','upperleg','lowerleg','heel','handprop','propHand','hand_prop','wristTwist','armTwist']
sides=['','_L','_R','L','R','_l','_r','Left','Right','_left','_right','l_','r_','L_','R_','left','right']
found={}
for b in bases:
    for s in sides:
        for name in (b+s, s+b):
            h=crc64(name)
            if h in hs and h not in found: found[h]=name
for i in range(1,6):
    for b in bases:
        for s in sides:
            for name in (f'{b}{i}{s}', f'{b}{s}{i}', f'{s}{b}{i}'):
                h=crc64(name)
                if h in hs and h not in found: found[h]=name
for h,i in sorted(hs.items(), key=lambda x:x[1]):
    print(i, h, found.get(h,''), 'parent', sk[i]['parent'])
