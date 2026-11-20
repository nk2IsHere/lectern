"""windows.py <start:end:every>...: windows_head.txt (a debug start as debug_frames.txt's) followed by
captures of each window of exe frames, every <every> frames, then the end; on stdout."""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
lines = [open(os.path.join(here, 'windows_head.txt')).read().rstrip('\n')]
at = 29  # the first frame number after the debug start (frames before it went to the project switch)
for w in sys.argv[1:]:
    a, b, e = (int(x) for x in w.split(':'))
    if a > at:
        lines.append('waitframes %d 3000' % (a - at))
    n = (b - a) // e + 1
    lines.append('capture C:/mcsm/oracle/harness/${VMD}/f %d %d "return GetFrameNumber(), H.kept(\'drive step\') or 0"' % (e, n))
    lines.append('waitframes %d 600' % (b - a + 1))
    lines.append('capture-stop')
    at = b + 1
lines += ['capture-flush', 'pause', 'events.log', 'every']
print('\n'.join(lines))
