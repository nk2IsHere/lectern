"""Writes the oracle's render lists (batch.py input) for each study.

usage: python3 lists.py <study> > <list.txt>
studies: mbeq, chanmix, objpan, compressor, pan51, mix51, dsp51
"""
import sys

DIS = "--i=4:0 --i=8:0 --i=12:0 --i=16:0"


def mbeq():
    sets = [(1000, 0.707, 6), (100, 2.0, -12), (10000, 0.3, 12), (40, 0.707, 0),
            (660, 0.707, 0), (11000, 0.707, 0), (517.306, 0.644, -6)]
    for t in range(1, 13):
        for k, (f, q, g) in enumerate(sets):
            print(f"render_dsp.py mbeq_t{t}_s{k} impulse 36 --seconds=0.25 "
                  f"--i=0:{t} --f=1:{f} --f=2:{q} --f=3:{g} {DIS}")
    # all five bands, as the Master Bank's buses and two events set them
    bus = "--i=0:9 --f=1:660 --f=2:0.707 --f=3:0 --i=4:7 --f=5:40 --f=6:0.707 --f=7:0 --i=8:8 --f=9:11000 --f=10:0.707 --f=11:0 --i=12:0 --i=16:0"
    print(f"render_dsp.py mbeq_bus noise:7 36 --seconds=1 {bus}")
    door = "--i=0:1 --f=1:833.118 --f=2:0.54 --f=3:0 --i=4:7 --f=5:69.33 --f=6:0.707 --f=7:-22.241 --i=8:9 --f=9:677.212 --f=10:0.707 --f=11:9.31 --i=12:0 --i=16:0"
    print(f"render_dsp.py mbeq_door noise:7 36 --seconds=1 {door}")
    print(f"render_dsp.py mbeq_door_imp impulse 36 --seconds=0.5 {door}")
    # mono input, and the cut-offs at their limits
    print(f"render_dsp.py mbeq_mono noise:3 36 --ch=1 --seconds=0.5 --i=0:9 --f=1:1000 --f=2:1 --f=3:9 {DIS}")
    print(f"render_dsp.py mbeq_lp22k impulse 36 --seconds=0.25 --i=0:3 --f=1:22000 --f=2:0.707 {DIS}")
    print(f"render_dsp.py mbeq_hp20 impulse 36 --seconds=0.25 --i=0:6 --f=1:20 --f=2:10 {DIS}")
    # changes while playing: frequency, gain, and the filter type
    print(f"render_dsp.py mbeq_sweepf sine:440:-6 36 --seconds=1 --i=0:9 --f=1:500 --f=2:2 --f=3:12 {DIS} --at=0.5:1:2000")
    print(f"render_dsp.py mbeq_sweepg noise:5 36 --seconds=1 --i=0:7 --f=1:300 --f=2:0.707 --f=3:-20 {DIS} --at=0.5:3:10")
    # the default parameters (band A low-pass 12 dB at 8 kHz)
    print("render_dsp.py mbeq_default impulse 36 --seconds=0.25")


def chanmix():
    for g in range(0, 7):
        print(f"render_dsp.py cm_g{g}_st noise:2 33 --seconds=0.25 --i=0:{g} --f=1:-6 --f=2:-12 --f=3:-3 --f=4:-80 --f=5:-1 --f=6:-2")
        print(f"render_dsp.py cm_g{g}_mono noise:2 33 --ch=1 --seconds=0.25 --i=0:{g} --f=1:-6 --f=2:-12 --f=3:-3 --f=4:-80 --f=5:-1 --f=6:-2")
        print(f"render_dsp.py cm_g{g}_51 noise:2 33 --ch=6 --seconds=0.25 --i=0:{g} --f=1:-6 --f=2:-12 --f=3:-3 --f=4:-80 --f=5:-1 --f=6:-2")
    # the Master Bank's settings
    for name, sets in (("music", "--f=3:-5"), ("master", "--f=4:-5"),
                       ("reverb", "--f=3:-5 --f=4:-80 --f=5:-5 --f=6:-5"), ("zero", "")):
        for ch in (1, 2, 6):
            print(f"render_dsp.py cm_{name}_{ch} noise:2 33 --ch={ch} --seconds=0.25 --i=0:4 {sets}")
    # a change while playing
    print("render_dsp.py cm_ramp sine:1000:-6 33 --seconds=0.5 --i=0:4 --f=1:0 --at=0.25:1:-20")


def objpan():
    # 2D (no 3D attributes set) at the bank's settings, then each rolloff
    for r in range(5):
        print(f"render_dsp.py op_r{r} noise:4 35 --ch=1 --seconds=0.25 --i=1:{r} --f=2:3 --f=3:35")
    print("render_dsp.py op_st noise:4 35 --ch=2 --seconds=0.25 --i=1:1 --f=2:3 --f=3:35")
    print("render_dsp.py op_gain noise:4 35 --ch=1 --seconds=0.25 --f=8:0.5")


def compressor():
    # linked (bank default) against per-channel, a stereo pair of unequal levels
    for linked in (1, 0):
        print(f"render_dsp.py comp_l{linked} stairs:1000:-30,-6,-20,-3:0.5 18 --rgain=0.3 --seconds=2 --f=0:-18 --f=1:4 --f=2:10 --f=3:100 --b=6:{linked}")
        print(f"render_dsp.py comp_l{linked}_mono stairs:1000:-30,-6,-20,-3:0.5 18 --ch=1 --seconds=2 --f=0:-18 --f=1:4 --f=2:10 --f=3:100 --b=6:{linked}")
        print(f"render_dsp.py comp_l{linked}_noise noise:9 18 --rgain=0.25 --seconds=1 --f=0:-24 --f=1:3 --f=2:5 --f=3:50 --b=6:{linked}")


def pan51():
    # 2D surround panning (mode 2) into 5.1 (the panner's target speaker
    # mode 6), as 760 S2 event panners do; mono and stereo inputs
    base = "--speakers=6 --raw --seconds=0.25 --i=0:2 --i=20:6"
    for d in (0, 15, 30, 45, 70, 90, 110, 135, 160, 180, -30, -90, -135):
        for e in (0, 90, 180, 270, 360):
            print(f"render_dsp.py pm_d{d}_e{e} noise:11 27 --ch=1 {base} --f=2:{d} --f=3:{e}")
    print(f"render_dsp.py pm_lfe0 noise:11 27 --ch=1 {base} --f=3:360 --f=5:0")
    print(f"render_dsp.py pm_lfe8 noise:11 27 --ch=1 {base} --f=3:360 --f=5:-8")
    print(f"render_dsp.py pm_rot noise:11 27 --ch=1 {base} --f=2:30 --f=3:90 --f=4:45")
    for mode in (0, 1):
        for d, e, sep, ax in ((0, 360, 60, 0), (0, 180, 60, 0), (0, 0, 60, 0), (90, 360, 60, 0),
                              (0, 360, 90, 0), (0, 360, 60, 30), (45, 120, 60, 0)):
            print(f"render_dsp.py ps_m{mode}_d{d}_e{e}_s{sep}_a{ax} noise:13 27 --ch=2 {base} "
                  f"--i=6:{mode} --f=2:{d} --f=3:{e} --f=7:{sep} --f=8:{ax}")
    # the 2D stereo position with a stereo target, for reference
    print("render_dsp.py pst_mono noise:11 27 --ch=1 --speakers=6 --raw --seconds=0.25 --i=0:1 --i=20:3 --f=1:30")


def dsp51():
    # the 1.09 DSPs on 5.1 signals in a 5.1 system (independent noise per
    # channel, so each output channel's mix can be solved for)
    g = "--f=1:-6 --f=2:-12 --f=3:-3 --f=4:-80 --f=5:-1 --f=6:-2"
    for grp in (0, 4):
        print(f"render_dsp.py cm51_g{grp} noise:23 33 --ch=6 --speakers=6 --raw --seconds=0.25 --i=0:{grp} {g}")
        print(f"render_dsp.py cm51_g{grp}_st noise:23 33 --ch=2 --speakers=6 --raw --seconds=0.25 --i=0:{grp} {g}")
        print(f"render_dsp.py cm51_g{grp}_mono noise:23 33 --ch=1 --speakers=6 --raw --seconds=0.25 --i=0:{grp} {g}")
    print("render_dsp.py mb51 noise:23 36 --ch=6 --speakers=6 --raw --seconds=0.5 --i=0:9 --f=1:1000 --f=2:1 --f=3:9 --i=4:0 --i=8:0 --i=12:0 --i=16:0")
    print("render_dsp.py comp51_unl noise:23 18 --ch=6 --speakers=6 --raw --seconds=1 --f=0:-30 --f=1:4 --f=2:5 --f=3:50 --b=6:0")
    for r in range(2):
        print(f"render_dsp.py op51_r{r} noise:4 35 --ch=1 --speakers=6 --raw --seconds=0.25 --i=1:{r} --f=2:3 --f=3:35")
    print("render_dsp.py op51_st noise:4 35 --ch=2 --speakers=6 --raw --seconds=0.25")


def mix51():
    # default channel-format conversions: 5.1 into a stereo master, mono and
    # stereo into a 5.1 master, no DSP
    print("render_dsp.py dmx_51to2 noise:17 none --ch=6 --seconds=0.25 --raw")
    print("render_dsp.py dmx_1to51 noise:17 none --ch=1 --speakers=6 --seconds=0.25 --raw")
    print("render_dsp.py dmx_2to51 noise:17 none --ch=2 --speakers=6 --seconds=0.25 --raw")
    print("render_dsp.py dmx_51to51 noise:17 none --ch=6 --speakers=6 --seconds=0.25 --raw")
    # DSPs on a 5.1 signal: per channel or linked
    print("render_dsp.py c51_comp noise:19 18 --ch=6 --speakers=6 --seconds=1 --raw --f=0:-30 --f=1:4 --f=2:5 --f=3:50")
    print("render_dsp.py c51_lim noise:19 11 --ch=6 --speakers=6 --seconds=1 --raw --f=1:-12 --b=3:1")
    print("render_dsp.py c51_rev impulse 19 --ch=6 --speakers=6 --seconds=2 --raw")
    print("render_dsp.py c51_rev_l impulse 19 --ch=6 --speakers=6 --seconds=2 --raw --chmask=1")
    print("render_dsp.py c51_eq3 noise:19 28 --ch=6 --speakers=6 --seconds=0.5 --raw --f=0:-12 --f=2:6")
    print("render_dsp.py c51_echo impulse 6 --ch=6 --speakers=6 --seconds=1 --raw --f=0:100")
    print("render_dsp.py c51_pan_bus noise:19 27 --ch=6 --speakers=6 --seconds=0.25 --raw --i=20:6")


if __name__ == "__main__":
    globals()[sys.argv[1]]()
