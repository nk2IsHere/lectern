"""own(head): a translated shader's declarations with its frame buffers swapped for
buffers.glsl's, as the slicer's splice does."""
import os, re

root = os.path.dirname(os.path.abspath(__file__)) + '/../../../../packages/mcsm_convert/lib/effects'
blocks = {m[1]: m[0] for m in re.finditer(r'uniform (\w+) \{[^}]*\} \w+;', open(root + '/buffers.glsl').read())}

def own(head):
    return re.sub(r'uniform (\w+) \{[^}]*\} cb\d+;', lambda m: blocks.get(m[1], m[0]), head)
