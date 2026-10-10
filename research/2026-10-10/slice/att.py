import sys, json, os, glob; sys.path.insert(0, sys.argv[1])
from crc import crc64
from resolve import *
print('check', crc64('head'), 'expect 65d5ebe568bb61ab')
SK='/Volumes/external/mcsm-data/converted/s1/skeletons'
skj=json.load(open(SK+'/skM1_jesse.json'))
print(type(skj), list(skj.keys())[:20] if isinstance(skj,dict) else len(skj))
