#!/usr/bin/env python3
"""Generate the "octopus" menu-bar animation frames (36x36, looping).

An original pixel octopus in a round, toy-like style that turns around in
place, the way the cat and the crab do.

A round body looks the same from every side, so its outline alone cannot
show a spin. The model therefore has two things that move as it turns: eye
holes on its face, which slide across and disappear round the back, and six
stubby legs set around it 60 degrees apart, which sweep past each other
underneath. The body is a sphere, the legs are capsules, and each
frame turns the model by 360/FRAMES degrees and projects it orthographically
from slightly above.

The result is drawn as pixel art: every cell of an 18x18 grid is either
filled or empty, decided by whether most of its sub-samples hit the model.
A sub-sample that lands on an eye (on the sphere, not covered by a leg) counts
as empty. The grid is scaled 2x, so on a Retina menu bar (18 pt box at scale
2 = 36 px) every cell lands on exactly two device pixels and the edges stay
sharp. Monochrome like the others: white on a dark menu bar, black on a light
one. The menu bar only uses the alpha channel, so the colour matters only for
the Settings preview.

History: long wavy tentacles were rejected as too realistic, and a flat round
octopus that waddled was asked to spin instead.

Standard library only; the PNG writer is shared with gen_crab_frames.py.

Usage: gen_octopus_frames.py <out-dark> <out-light> [preview.png]
"""
import math, os, sys

from gen_crab_frames import INK, png

GRID = 18
SCALE = 2
FRAMES = 8                # 45 degrees per frame
TILT = math.radians(14)   # camera looks this far down
SUB = 4                   # SUB x SUB samples per cell
FILL = 0.5                # share of samples that fills a cell
MARGIN = 0.5              # cells kept clear on the widest side

# Model space: x to the octopus's right, y up, z out of its face.
BODY_CENTER = (0.0, 0.25, 0.0)
# 1.0 left a one-cell bump on each side at the widest row, which read as ears.
BODY_RADIUS = 1.05

# Eyes: centre direction on the sphere as (azimuth, elevation) in radians,
# measured from the front, and the half-size of each eye in those angles.
EYES = [(-0.42, 0.15), (0.42, 0.15)]
EYE_HALF = (0.20, 0.32)

# Legs: one per azimuth, from under the body out and down to a rounded foot.
# Six legs 60 degrees apart; the frames step 45 degrees, so the pattern under
# the body changes on every frame. Four legs 90 degrees apart merged into two
# thick stumps from the front.
LEG_AZIMUTHS = [math.radians(a) for a in (30, 90, 150, 210, 270, 330)]
LEG_RADIUS = 0.20


def legs():
    parts = []
    for a in LEG_AZIMUTHS:
        sx, sz = math.sin(a), math.cos(a)
        hip = (0.45 * sx, -0.35, 0.45 * sz)
        foot = (0.95 * sx, -1.05, 0.95 * sz)
        parts.append((hip, foot))
    return parts


LEGS = legs()


def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def body_hit(o, d):
    """Nearest point where the ray o + t*d (d unit) enters the body, or None."""
    oc = sub(o, BODY_CENTER)
    b = dot(oc, d)
    disc = b * b - (dot(oc, oc) - BODY_RADIUS ** 2)
    if disc < 0:
        return None
    t = -b - math.sqrt(disc)
    return (o[0] + t * d[0], o[1] + t * d[1], o[2] + t * d[2])


def leg_hit(o, d):
    """Does the ray pass within LEG_RADIUS of any leg segment?"""
    for a, b in LEGS:
        v = sub(b, a)
        w = sub(o, a)
        vv, dv, dw = dot(v, v), dot(d, v), dot(d, w)
        denom = vv - dv * dv
        s = 0.0 if denom < 1e-12 else min(1.0, max(0.0, (dot(v, w) - dv * dw) / denom))
        t = s * dv - dw
        p = (w[0] + t * d[0] - s * v[0], w[1] + t * d[1] - s * v[1], w[2] + t * d[2] - s * v[2])
        if dot(p, p) <= LEG_RADIUS ** 2:
            return True
    return False


def on_eye(p):
    n = sub(p, BODY_CENTER)
    azimuth = math.atan2(n[0], n[2])
    elevation = math.asin(max(-1.0, min(1.0, n[1] / BODY_RADIUS)))
    return any(((azimuth - ea) / EYE_HALF[0]) ** 2 + ((elevation - ee) / EYE_HALF[1]) ** 2 <= 1
               for ea, ee in EYES)


def ray(angle, X, Y):
    """The view ray through image point (X, Y), in model space for an
    octopus turned by `angle` about its vertical axis."""
    ct, st = math.cos(TILT), math.sin(TILT)
    o = (X, Y * ct + 100 * st, -Y * st + 100 * ct)
    d = (0.0, -st, -ct)
    ca, sa = math.cos(-angle), math.sin(-angle)
    rot = lambda p: (ca * p[0] + sa * p[2], p[1], -sa * p[0] + ca * p[2])
    return rot(o), rot(d)


def solid(angle, X, Y):
    o, d = ray(angle, X, Y)
    if leg_hit(o, d):
        return True
    p = body_hit(o, d)
    return p is not None and not on_eye(p)


def covered(angle, X, Y):
    o, d = ray(angle, X, Y)
    return leg_hit(o, d) or body_hit(o, d) is not None


def bounds(span=2.0, n=100):
    xs, ys = [], []
    for f in range(FRAMES):
        angle = 2 * math.pi * f / FRAMES
        for j in range(n):
            for i in range(n):
                X = -span + 2 * span * (i + 0.5) / n
                Y = span - 2 * span * (j + 0.5) / n
                if covered(angle, X, Y):
                    xs.append(X)
                    ys.append(Y)
    return min(xs), max(xs), min(ys), max(ys)


def render():
    """Filled cells per frame, as sets of (x, y) on the GRID."""
    x0, x1, y0, y1 = bounds()
    scale = (GRID - 2 * MARGIN) / max(x1 - x0, y1 - y0)   # cells per model unit
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    frames = []
    for f in range(FRAMES):
        angle = 2 * math.pi * f / FRAMES
        cells = set()
        for gy in range(GRID):
            for gx in range(GRID):
                hit = 0
                for sj in range(SUB):
                    for si in range(SUB):
                        X = cx + (gx + (si + 0.5) / SUB - GRID / 2) / scale
                        Y = cy - (gy + (sj + 0.5) / SUB - GRID / 2) / scale
                        hit += solid(angle, X, Y)
                if hit >= FILL * SUB * SUB:
                    cells.add((gx, gy))
        frames.append(cells)
    return frames


def write_set(directory, ink, frames):
    os.makedirs(directory, exist_ok=True)
    for old in os.listdir(directory):
        if old.startswith("frame-") and old.endswith(".png"):
            os.remove(os.path.join(directory, old))
    size = GRID * SCALE
    for index, cells in enumerate(frames):
        data = png(size, size, lambda x, y: (*ink, 255) if (x // SCALE, y // SCALE) in cells else (0, 0, 0, 0))
        with open(os.path.join(directory, "frame-%02d.png" % index), "wb") as f:
            f.write(data)


def write_preview(path, frames, zoom=10):
    """Every frame side by side, white on dark and black on light, for review."""
    cell, gap = GRID * zoom, zoom * 2
    width = len(frames) * (cell + gap) + gap
    height = 2 * (cell + gap) + gap
    def pixel(x, y):
        band = 0 if y < cell + gap + gap // 2 else 1
        bg = (30, 30, 30) if band == 0 else (236, 236, 236)
        fy = y - gap - band * (cell + gap)
        index, fx = divmod(x - gap, cell + gap)
        if x < gap or fy < 0 or fy >= cell or fx >= cell or index >= len(frames):
            return (*bg, 255)
        if (fx // zoom, fy // zoom) in frames[index]:
            return (*INK["dark" if band == 0 else "light"], 255)
        return (*bg, 255)
    with open(path, "wb") as f:
        f.write(png(width, height, pixel))


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    frames = render()
    write_set(sys.argv[1], INK["dark"], frames)
    write_set(sys.argv[2], INK["light"], frames)
    if len(sys.argv) == 4:
        write_preview(sys.argv[3], frames)
