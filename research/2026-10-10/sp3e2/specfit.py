"""Port of GameApp.exe's specular band fit (0x668ce0 -> 0x668ba0 -> 0x668760): given a triangle set's
mSpecularPower P, find FactorA/FactorB so that sat(x*A+B)^2 is the minimax fit of x^(P/4) on [0,1]
(line through (1,1), touching x^(P/4)^(1/2) at the bisected point), plus ToonThreshold = 0.5^(4/P).
Usage: specfit.py P [P ...]"""
import math, sys
def powf(a, b):
    return 0.0 if a <= 0 and b > 0 else a ** b
def side_err(p, n, A, B, lo, hi):
    x0 = -B / A
    for _ in range(100):                                   # 0x6687b5 loop: bisect on g' - f'
        m = (lo + hi) * 0.5
        dg = 0.0 if x0 > m else powf(m * A + B, n - 1) * (n * A)
        df = powf(m, p - 1) * p
        if dg - df < 0: lo = m
        else: hi = m
        if abs(lo - hi) <= 1e-4: break
    g = 0.0 if x0 > m else powf(m * A + B, n)
    return abs(g - powf(m, p))
def fit(P, n=2.0):
    p = P * 0.25                                           # 0x668ceb
    if n > p: return 1.0, 0.0, math.exp(math.log(0.5) / p) if p > 0 else 0.0
    r = p / n; lo, hi = 0.0, 1.0; A = B = None
    for _ in range(100):                                   # 0x668bf5 loop
        mid = (hi + lo) * 0.5
        A = (powf(mid, r) - 1.0) / (mid - 1.0); B = 1.0 - A
        e0 = side_err(p, n, A, B, 0.0, mid); e1 = side_err(p, n, A, B, mid, 1.0)
        if e1 > e0: lo = mid
        else: hi = mid
        if abs(e0 - e1) <= 1e-4: break
    return A, B, math.exp(math.log(0.5) / p)
if __name__ == '__main__':
    for a in sys.argv[1:]:
        A, B, T = fit(float(a)); print('P=%s  FactorA=%.6f FactorB=%.6f ToonThreshold=%.6f' % (a, A, B, T))
