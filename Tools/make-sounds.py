#!/usr/bin/env python3
"""Génère les sons 8-bit de Clawd dans Resources/ (WAV 44,1 kHz mono).
Usage : python3 Tools/make-sounds.py"""
import math, struct, wave, os

SR = 44100
def note(freq, dur, vol=1.0, duty=0.25):
    n = int(SR * dur); out = []
    for i in range(n):
        t = i / SR
        ph = (t * freq) % 1.0
        v = 1.0 if ph < duty else -1.0           # onde « pulse » façon console 8-bit
        att = min(1.0, i / (SR * 0.004))          # attaque 4 ms (pas de clic)
        dec = math.exp(-t * 7 / max(dur, 0.05))   # décroissance douce
        out.append(v * att * dec * vol)
    return out
def rest(dur): return [0.0] * int(SR * dur)

def finish(samples, name):
    # léger lissage (adoucit l'onde carrée) + petit écho
    sm = []; prev = 0.0
    for s in samples: prev += 0.35 * (s - prev); sm.append(prev)
    d = int(SR * 0.09); tail = sm + [0.0] * (d * 3)
    for i in range(d, len(tail)): tail[i] += 0.28 * tail[i - d]
    peak = max(abs(x) for x in tail) or 1
    gain = 0.42 / peak
    path = os.path.join(os.path.dirname(__file__), "..", "Resources", name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, x * gain)) * 32767)) for x in tail))
    print("OK →", os.path.normpath(path))

G5, C6, E6, G6, E5, C5 = 784, 1047, 1319, 1568, 659, 523
# Terminé : petit arpège qui monte, joyeux
finish(note(G5, .06) + note(C6, .06) + note(E6, .06) + note(G6, .26), "clawd-done.wav")
# Attend ta réponse : double « ping » pour attirer l'attention
finish(note(E6, .09) + rest(.06) + note(E6, .16), "clawd-waiting.wav")
# Erreur : trois notes qui descendent
finish(note(G5, .08, duty=.5) + note(E5, .08, duty=.5) + note(C5, .22, duty=.5), "clawd-error.wav")
