#!/usr/bin/env python3
"""効果音wavを生成する（バイナリをリポジトリに置かないため）。
フォント assets/noto.ttf はワークフロー側で取得する。"""
import math, os, random, struct, wave

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets")
os.makedirs(OUT, exist_ok=True)
random.seed(42)

def save(name, samples):
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        frames = b"".join(struct.pack("<h", max(-32767, min(32767, int(s * 32767)))) for s in samples)
        w.writeframes(frames)
    print("wrote", path, len(samples))

def tone(dur, f0, f1, vol=0.5, shape="sine"):
    n = int(SR * dur); out = []
    for i in range(n):
        t = i / SR; f = f0 + (f1 - f0) * (i / n)
        env = 1.0 - i / n
        if shape == "noise":
            v = random.uniform(-1, 1)
        elif shape == "square":
            v = 1.0 if math.sin(2 * math.pi * f * t) >= 0 else -1.0
            v *= 0.4
        else:
            v = math.sin(2 * math.pi * f * t)
        out.append(v * vol * env * env)
    return out

def mix(*tracks):
    n = max(len(t) for t in tracks)
    out = [0.0] * n
    for t in tracks:
        for i, v in enumerate(t):
            out[i] += v
    peak = max(1.0, max(abs(v) for v in out))
    return [v / peak * 0.9 for v in out]

save("swing.wav", tone(0.12, 900, 300, 0.35, "noise"))
save("hit.wav", mix(tone(0.18, 220, 60, 0.8), tone(0.10, 0, 0, 0.4, "noise")))
save("guard.wav", tone(0.10, 1400, 1100, 0.4, "square"))
save("jump.wav", tone(0.15, 300, 800, 0.4))
save("special.wav", mix(tone(0.35, 500, 1500, 0.5), tone(0.35, 1000, 2000, 0.25)))
ko = tone(0.7, 400, 50, 0.8)
ko = mix(ko, [0.0] * int(SR * 0.05) + tone(0.5, 1200, 300, 0.3, "square"))
save("ko.wav", ko)
