"""Listen-check without playback (plan 3d Task 7): a capture's audio.wav
against its events.jsonl. Prints the RMS envelope in 0.5 s steps with the
events that fall in each step, and the RMS inside each voice line versus the
gaps between lines; writes a spectrogram PNG next to the WAV when matplotlib
is available.

usage: python3 listen_check.py <capture dir>
"""
import json, sys
import numpy as np

RATE = 48000


def read_wav(path):
    data = open(path, 'rb').read()
    ch = int.from_bytes(data[22:24], 'little')
    i = 12
    while i < len(data):
        cid, size = data[i:i + 4], int.from_bytes(data[i + 4:i + 8], 'little')
        if cid == b'data':
            x = np.frombuffer(data[i + 8:i + 8 + size], dtype=np.float32)
            return x.reshape(-1, ch).mean(axis=1)
        i += 8 + size
    raise ValueError('no data chunk')


def db(x):
    return 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-12)


def main(d):
    x = read_wav(f'{d}/audio.wav')
    events = [json.loads(l) for l in open(f'{d}/events.jsonl')]
    print(f'{len(x) / RATE:.2f} s of audio, {len(events)} events')
    step = RATE // 2
    for k in range(0, len(x), step):
        t0, t1 = k / RATE, (k + step) / RATE
        here = [e for e in events if t0 <= e['t'] < t1 and e['type'] in ('line_start', 'line_end', 'sound', 'camera', 'chore_start')]
        tags = ', '.join(
            f"{e['type']}:{str(e.get('event') or e.get('id') or e.get('name') or e.get('file'))[-28:]}" for e in here)
        print(f'{t0:6.1f} {db(x[k:k + step]):7.1f} dB  {tags}')
    lines, start = [], {}
    for e in events:
        if e['type'] == 'line_start':
            start[e['id']] = e['t']
        elif e['type'] == 'line_end' and e['id'] in start:
            lines.append((start.pop(e['id']), e['t']))
    inside = np.concatenate([x[int(a * RATE):int(b * RATE)] for a, b in lines]) if lines else np.zeros(1)
    mask = np.ones(len(x), bool)
    for a, b in lines:
        mask[int(a * RATE):int(b * RATE)] = False
    print(f'voice lines: {len(lines)}; RMS inside {db(inside):.1f} dB, outside {db(x[mask]):.1f} dB')
    try:
        import matplotlib
        matplotlib.use('Agg')
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(16, 5))
        ax.specgram(x, NFFT=2048, Fs=RATE, noverlap=1024, cmap='magma')
        for a, b in lines:
            ax.axvspan(a, b, color='cyan', alpha=0.12)
        ax.set_ylim(0, 12000)
        fig.savefig(f'{d}/spectrogram.png', dpi=80, bbox_inches='tight')
        print(f'{d}/spectrogram.png')
    except ImportError:
        write_png_spectrogram(x, lines, f'{d}/spectrogram.png')
        print(f'{d}/spectrogram.png')


def write_png_spectrogram(x, lines, path, hop=1024, n=2048, top=12000):
    """A grayscale spectrogram PNG (numpy + zlib only); voice lines get a
    bright marker row along the bottom."""
    import struct, zlib
    w = np.hanning(n)
    frames = [x[i:i + n] * w for i in range(0, len(x) - n, hop)]
    s = np.abs(np.fft.rfft(np.array(frames), axis=1))
    s = s[:, :int(top / (RATE / n))]
    img = 20 * np.log10(s + 1e-9)
    img = np.clip((img - img.max() + 80) / 80, 0, 1)
    img = (img.T[::-1] * 255).astype(np.uint8)
    mark = np.zeros((6, img.shape[1]), np.uint8)
    for a, b in lines:
        mark[:, int(a * RATE / hop):int(b * RATE / hop)] = 255
    img = np.vstack([img, mark])
    h, wd = img.shape
    raw = b''.join(b'\x00' + img[r].tobytes() for r in range(h))
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', wd, h, 8, 0, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')
    open(path, 'wb').write(png)


if __name__ == '__main__':
    main(sys.argv[1])
