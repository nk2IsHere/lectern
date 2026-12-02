"""A splitmix64 generator whose draws the mcsm_enlighten crate's tests make
the same way (tests/common/mod.rs, `Rng`), so a test rebuilds the vectors'
random inputs and a fixture holds only the exe's results."""

MASK = 0xFFFFFFFFFFFFFFFF


class Rng:
    def __init__(self, seed):
        self.state = seed & MASK

    def u64(self):
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
        return z ^ (z >> 31)

    def unit(self):
        """A double in [0, 1) from the top 53 bits."""
        return (self.u64() >> 11) * (1.0 / (1 << 53))

    def below(self, n):
        return self.u64() % n
