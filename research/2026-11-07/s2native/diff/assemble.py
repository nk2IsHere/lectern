#!/usr/bin/env python3
"""A translated shader's declarations and main() around a hand-written body."""
import sys
src, body, out = sys.argv[1:4]
t = open(src).read()
a = t.index('void shaderMain() {')
b = t.index('void main() {')
open(out, 'w').write(t[:a] + open(body).read() + '\n' + t[b:])
