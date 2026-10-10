# Compute fractional hex digits of pi (Machin formula, big ints) -> 1042 u32 words for Blowfish init.
import sys
def arctan_inv(x, unity):
    total = term = unity // x; x2 = x*x; n = 1; sign = -1
    while term:
        term //= x2; total += sign * (term // (2*n+1)); sign = -sign; n += 1
    return total
bits = 1042*32 + 64
unity = 1 << bits
pi = 4*(4*arctan_inv(5, unity) - arctan_inv(239, unity))
frac = pi - (3 << bits)
words = []
for i in range(1042):
    shift = bits - 32*(i+1)
    words.append((frac >> shift) & 0xFFFFFFFF)
assert words[0] == 0x243F6A88 and words[18] == 0xD1310BA6, (hex(words[0]), hex(words[18]))
print(' '.join('%08x' % w for w in words))
