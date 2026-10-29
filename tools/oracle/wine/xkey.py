#!/usr/bin/env python3
"""xkey.py <keysym name> [display] : press and release one key on an X server
through XTEST (libXtst), as a keyboard would. For the Wine oracle's headless
Xvfb (:77), e.g. F12 to make RenderDoc's layer capture the next frame. Never
point it at the user's displays :0/:1."""
import ctypes
import sys
import time

name = sys.argv[1]
disp = sys.argv[2].encode() if len(sys.argv) > 2 else b":77"
if disp in (b":0", b":1"):
    sys.exit("refusing to send keys to the user's display")
x11 = ctypes.CDLL("libX11.so.6")
xtst = ctypes.CDLL("libXtst.so.6")
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
x11.XStringToKeysym.restype = ctypes.c_ulong
x11.XStringToKeysym.argtypes = [ctypes.c_char_p]
x11.XKeysymToKeycode.restype = ctypes.c_ubyte
x11.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
x11.XFlush.argtypes = [ctypes.c_void_p]
x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
xtst.XTestFakeKeyEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]
d = x11.XOpenDisplay(disp)
if not d:
    sys.exit("cannot open display %s" % disp.decode())
code = x11.XKeysymToKeycode(d, x11.XStringToKeysym(name.encode()))
if not code:
    sys.exit("no keycode for %s" % name)
xtst.XTestFakeKeyEvent(d, code, 1, 0)
x11.XFlush(d)
time.sleep(0.2)
xtst.XTestFakeKeyEvent(d, code, 0, 0)
x11.XFlush(d)
x11.XCloseDisplay(d)
print("sent %s (keycode %d) to %s" % (name, code, disp.decode()))
