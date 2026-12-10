#!/usr/bin/env python3
"""Trims leading silence and normalises a mono 16-bit WAV to a target peak (sound effects).
Optional 4th argument: maximum length in seconds; the end is faded out over 60 ms (removes noisy tails)."""
import struct, sys, wave
src, dst, target = sys.argv[1], sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else 0.8
w = wave.open(src); n = w.getnframes(); sr = w.getframerate()
d = list(struct.unpack('<%dh' % n, w.readframes(n)))
peak = max(abs(x) for x in d) or 1
start = next((i for i, x in enumerate(d) if abs(x) > 0.05 * peak), 0)
start = max(0, start - int(sr * 0.005))
gain = target * 32767 / peak
d = [max(-32768, min(32767, int(x * gain))) for x in d[start:]]
if len(sys.argv) > 4:
    keep = int(float(sys.argv[4]) * sr); fade = int(0.06 * sr)
    d = d[:keep]
    for i in range(max(0, len(d) - fade), len(d)):
        d[i] = int(d[i] * (len(d) - i) / fade)
o = wave.open(dst, 'w'); o.setnchannels(1); o.setsampwidth(2); o.setframerate(sr)
o.writeframes(struct.pack('<%dh' % len(d), *d)); o.close()
print(f"{dst}: trimmed {start / sr:.2f}s, gain {gain:.1f}")
