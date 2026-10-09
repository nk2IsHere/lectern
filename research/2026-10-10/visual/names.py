import sys
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from hdr import crc64
RV='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/'
_cache={}
def namemap(season):
    if season in _cache: return _cache[season]
    m={}
    for l in open(RV+season+'_names.txt'):
        n=l.strip().split('\t')[0]
        m[crc64(n.lower())]=n
    _cache[season]=m; return m
