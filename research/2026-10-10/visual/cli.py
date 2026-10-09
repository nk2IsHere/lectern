import subprocess
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/'
def cat(season,name):
    return subprocess.run([SP+'mcsm','cat',season,name],cwd='/Users/nk2/Desktop/mcsm',capture_output=True,check=True).stdout
def names(season,ext):
    out=[]
    for l in open(SP+'research-visual/%s_names.txt'%season):
        n=l.rstrip('\n').split('\t')[0]
        if n.lower().endswith('.'+ext): out.append(n)
    return out
