import sys; sys.path.insert(0, sys.argv[1])
from crc import crc64
for n in ['Transition Map','Agent Map','Chore Agent Map','Agent Transition Map','Transition Agent Map','Chore Transition Map','Agent Name Map','Transition Map - Agent Map','Agent Remap','Chore Agent Remap','Agent Mapping','Transition Map Agents','Transition Map: Agent Map','Agent Transition','Transition Agents']:
    print(crc64(n), n)
