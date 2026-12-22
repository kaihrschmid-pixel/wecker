"""Erzeugt die Wecktöne in assets/klang (alle Melodien sind gemeinfrei, der Klang ist selbst synthetisiert).

Unter 30 Sekunden, weil iOS längere Wecktöne nicht abspielt. Aufruf: python3 tool/klaenge.py
"""
import wave
from pathlib import Path

import numpy as np

SR = 22050
MAX = 28.0
ZIEL = Path(__file__).resolve().parent.parent / "assets/klang"

FLOETE = ([1, .35, .08, .03], .06, 0.0)
GLOCKE = ([1, .1, .45, .05, .25, .04, .12], .004, 3.0)  # klingt aus
BLECH = ([1, .7, .55, .4, .25, .15], .03, 0.0)
ZUPF = ([1, .5, .3, .2, .1], .004, 5.0)


def ton(aus, midi, start, dauer, laut, art):
    obertoene, an, abkling = art
    n = int((dauer + .15) * SR)
    x = np.arange(n) / SR
    f = 440 * 2 ** ((midi - 69) / 12)
    s = sum(k * np.sin(2 * np.pi * f * (i + 1) * x) for i, k in enumerate(obertoene) if f * (i + 1) < SR / 2) / sum(obertoene)
    s *= np.minimum(x / an, 1) * np.exp(-abkling * x)
    s *= np.where(x < dauer, 1, np.clip(1 - (x - dauer) / .15, 0, 1))
    i = int(start * SR)
    e = min(len(aus), i + n)
    if e > i:
        aus[i:e] += s[:e - i] * laut


def melodie(name, noten, schlag, grund, art, bass=None):
    """noten: (Halbtöne über Grundton oder None, Länge in Schlägen). Wird bis kurz vor 30 s wiederholt, jede Runde etwas voller."""
    laenge = sum(l for _, l in noten) * schlag
    runden = max(1, int(MAX // laenge))
    aus = np.zeros(int(min(MAX, runden * laenge) * SR))
    for r in range(runden):
        t = r * laenge
        for h, l in noten:
            if h is not None:
                ton(aus, grund + h, t, l * schlag * .92, .5, art)
                if r % 2:
                    ton(aus, grund + h - 12, t, l * schlag * .92, .25, art)
            t += l * schlag
        if bass:
            takt, folge = bass
            for i in range(int(laenge / (takt * schlag))):
                ton(aus, grund + folge[i % len(folge)] - 24, r * laenge + i * takt * schlag, takt * schlag * .8, .3, ZUPF)
    aus *= .92 / np.abs(aus).max()
    ZIEL.mkdir(parents=True, exist_ok=True)
    with wave.open(str(ZIEL / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((aus * 32767).astype("<i2").tobytes())
    print(name, round(len(aus) / SR, 1), "s")


# Grieg: Morgenstimmung
melodie("morgenstimmung", [(7, 1), (4, 1), (2, 1), (0, 1), (2, 1), (4, 1), (7, 1), (4, 1), (2, 1), (0, 1), (2, .5), (4, .5), (2, .5), (4, .5),
                           (7, 1), (4, 1), (7, 1), (9, 1), (4, 1), (9, 1), (7, 1), (4, 1), (2, 1), (0, 3)], .5, 76, FLOETE, (6, [0, 0, -3, 0]))
# Beethoven: Ode an die Freude
A = [(4, 1), (4, 1), (5, 1), (7, 1), (7, 1), (5, 1), (4, 1), (2, 1), (0, 1), (0, 1), (2, 1), (4, 1)]
melodie("ode_an_die_freude", A + [(4, 1.5), (2, .5), (2, 2)] + A + [(2, 1.5), (0, .5), (0, 2)], .4, 72, GLOCKE, (4, [0, 7, 0, 7, 0, 7, 7, 0]))
# Vivaldi: Der Frühling
V = [(4, 1), (4, 1), (4, 1), (2, .5), (0, .5), (7, 3), (7, .5), (5, .5)]
melodie("fruehling", [(0, 1)] + V + V + [(4, 1), (5, .5), (7, .5), (5, 1), (4, 1), (2, 2), (None, 1)], .3, 76, ZUPF)
# Offenbach: Cancan
C = [(2, 1), (5, 1), (4, 1), (2, 1), (7, 2), (7, 2), (7, 1), (9, 1), (4, 1), (5, 1), (2, 2), (2, 2), (2, 1), (5, 1), (4, 1), (2, 1)]
melodie("cancan", [(0, 4)] + C + [(0, 1), (12, 1), (11, 1), (9, 1), (7, 1), (5, 1), (4, 1), (2, 1)]
        + [(0, 4)] + C + [(0, 1), (7, 1), (2, 1), (4, 1), (0, 2), (None, 2)], .17, 72, BLECH, (2, [0, 7]))
# Rossini: Wilhelm Tell
T = [(7, .5), (7, .5), (7, 1), (7, .5), (7, .5), (7, 1), (7, .5), (7, .5), (12, 1), (14, 1), (16, 1)]
melodie("wilhelm_tell", T + [(7, .5), (7, .5), (7, 1), (7, .5), (7, .5), (7, 1), (12, .5), (16, .5), (16, 1), (14, 1), (11, 1), (7, 1)]
        + T + [(12, .5), (16, .5), (19, 3), (17, .5), (16, .5), (14, .5), (12, .5), (16, 1), (12, 1), (12, 1)], .2, 67, BLECH, (2, [0, 7]))
