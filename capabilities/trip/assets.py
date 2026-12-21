"""Local trial assets: generated sounds and the player's own fish portraits.

Sounds are synthesised here (original, no samples). Portraits are never in Git: they are
rendered from the player's own game files (captures/fish-models, see capabilities/trip/README.md)
and only packed here into the raw format club_phone.dll reads:
  b"LFCP" + u16 width + u16 height (little endian) + width*height RGBA bytes.
"""
import math
from pathlib import Path
import struct
import wave

RATE = 22050


def tone(notes, length, decay, gain=0.5):
    """notes: (start s, frequency Hz). A soft bell: sine plus a quiet octave, exponential decay."""
    out = [0.0] * int(RATE * length)
    for start, f in notes:
        for i in range(int(RATE * start), len(out)):
            t = i / RATE - start
            env = math.exp(-t * decay) * min(1.0, t * 400)
            out[i] += env * (math.sin(2 * math.pi * f * t) + 0.25 * math.sin(4 * math.pi * f * t))
    peak = max(1e-9, max(abs(v) for v in out))
    return [int(32767 * gain * v / peak) for v in out]


SOUNDS = {
    "sale": tone([(0.0, 659.3), (0.09, 880.0)], 0.55, 7.0),
    "order": tone([(0.0, 523.3), (0.08, 659.3), (0.16, 784.0), (0.26, 1046.5)], 0.9, 5.0),
    "market": tone([(0.0, 220.0), (0.18, 261.6), (0.36, 207.7)], 1.0, 3.5, 0.45),
}


def write_sounds(dest):
    for name, pcm in SOUNDS.items():
        with wave.open(str(Path(dest) / f"{name}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))


def pack_portraits(src, dest, keys):
    """PNG per 16-digit species key in src -> dest/<KEY>.rgba. Returns how many were packed."""
    from PIL import Image  # only needed when the player has rendered portraits
    dest = Path(dest)
    dest.mkdir(exist_ok=True)
    n = 0
    for key in keys:
        png = Path(src) / f"{key}.png"
        if not png.is_file():
            continue
        im = Image.open(png).convert("RGBA")
        if im.size != (200, 110):
            im = im.resize((200, 110), Image.Resampling.LANCZOS)
        (dest / f"{key}.rgba").write_bytes(b"LFCP" + struct.pack("<HH", *im.size) + im.tobytes())
        n += 1
    return n
