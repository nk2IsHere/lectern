# rdc_enlmaps.py: the Enlighten output maps of one RenderDoc capture of the S2 oracle (every
# R8G8B8A8 2D array of two layers, the per-system maps formats/s2/enlighten.md "Output" names), as
# they stand at the frame's last event. Runs inside RenderDoc 1.46's qrenderdoc on the workstation:
#   HOME=<dir> DISPLAY=<Xvfb> RDC_IN=<capture.rdc> RDC_OUT=<dir> qrenderdoc --python <abs>/rdc_enlmaps.py
# Writes <dir>/map_<w>x<h>_l<layer>.bin (raw RGBA8, rows top first) and <dir>/log.txt.
import os
import traceback

import renderdoc as rd

IN, OUT = os.environ['RDC_IN'], os.environ['RDC_OUT']
os.makedirs(OUT, exist_ok=True)
log = open(OUT + '/log.txt', 'w')


def say(*a):
    log.write(' '.join(str(x) for x in a) + '\n')
    log.flush()


def main():
    rd.InitialiseReplay(rd.GlobalEnvironment(), [])
    cap = rd.OpenCaptureFile()
    if cap.OpenFile(IN, '', None) != rd.ResultCode.Succeeded:
        say('open failed')
        return
    res, ctl = cap.OpenCapture(rd.ReplayOptions(), None)
    if res != rd.ResultCode.Succeeded:
        say('replay failed', res)
        return
    last = ctl.GetRootActions()[-1]
    while last.children:
        last = last.children[-1]
    ctl.SetFrameEvent(last.eventId, True)
    for t in ctl.GetTextures():
        f = t.format
        if t.arraysize != 2 or f.compCount != 4 or f.compByteWidth != 1 or t.depth != 1:
            continue
        for layer in range(2):
            data = bytes(ctl.GetTextureData(t.resourceId, rd.Subresource(0, layer, 0)))
            name = 'map_%dx%d_l%d.bin' % (t.width, t.height, layer)
            open('%s/%s' % (OUT, name), 'wb').write(data)
            say(int(t.resourceId), name, len(data))
    ctl.Shutdown()
    cap.Shutdown()
    rd.ShutdownReplay()


try:
    main()
except Exception:
    say(traceback.format_exc())
log.close()
os._exit(0)
