"""Runs many renders in one Wine process: each line of a list file (in
C:\\mcsm\\fmod109\\in) is a script name and its arguments, e.g.
`render_dsp.py eq_lp12_1k impulse 36 --i=0:1 --f=1:1000`.

usage: python batch.py <list.txt>
"""
import importlib, shlex
import fmod109 as F


def main(argv):
    mods = {}
    path = rf"C:\mcsm\fmod109\in\{argv[0]}"
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        script, *args = shlex.split(line)
        name = script.removesuffix(".py")
        mod = mods.get(name) or mods.setdefault(name, importlib.import_module(name))
        mod.main(args)


if __name__ == "__main__":
    F.run_main(main)
