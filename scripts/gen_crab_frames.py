#!/usr/bin/env python3
"""Generate the "crab" menu-bar animation frames (48x48, looping).

An original crab that turns around in place, the way the cat does: a
turntable spin about its vertical axis, seen from slightly above, drawn as a
smooth-edged silhouette at the cat's size (48 px for the 18 pt bar box).

The crab is a small model made of boxes: a stepped shell, two eye stalks,
two raised pincers and three stubby legs per side. Each frame rotates the
model by 360/FRAMES degrees and projects it orthographically. A pixel's alpha
is the share of its sub-samples whose view ray passes through any box, which
gives the same soft edge the cat has. The hit test is the closed-form slab
test, so nothing is ray-marched.

Monochrome like the cat and parrot: white on a dark menu bar, black on a
light one. The menu bar only uses the alpha channel (StatusItemRunnerLayer
tints each frame), so the colour matters only for the Settings preview.

History: a flat pixel crab that walked sideways was replaced at the user's
request to spin like the cat; a smooth model with jointed legs that followed
was rejected as too realistic.

Standard library only (zlib + struct write the PNGs).

Usage: gen_crab_frames.py <out-dark> <out-light> [preview.png]
"""
import math, os, struct, sys, zlib

SIZE = 48           # frame edge in px, like the cat
MARGIN = 1.5        # px kept clear on the widest side
FRAMES = 8          # 45 degrees per frame
TILT = math.radians(8)   # camera looks this far down; 22 merged the shapes into blobs on the diagonal frames
SUB = 4             # SUB x SUB samples per pixel
INK = {"dark": (255, 255, 255), "light": (0, 0, 0)}


# Model space, in cube units: x to the crab's right, y up, z out of its face.
# The crab is a handful of boxes, so it reads as a chunky toy rather than an
# animal: an earlier smooth version with jointed legs was rejected as too
# realistic.
def box(x0, x1, y0, y1, z0, z1):
    return ("box", (x0, y0, z0), (x1, y1, z1))


def both_sides(make):
    """A part and its mirror on the other side (x -> -x)."""
    def flip(b):
        _, lo, hi = b
        return ("box", (-hi[0], lo[1], lo[2]), (-lo[0], hi[1], hi[2]))
    parts = make()
    return parts + [flip(b) for b in parts]


# A low, wide shell with a smaller step on top.
SHELL = [box(-4, 4, 0, 3, -3, 3), box(-3, 3, 3, 4, -2, 2)]

# Two short eye stalks at the front of the top step.
EYES = both_sides(lambda: [box(1, 2, 4, 6, 1, 2)])

# An arm out of each side, rising into a big open pincer: a palm block with
# two fingers and a gap between them.
CLAWS = both_sides(lambda: [
    box(4, 6, 1, 2, 0.5, 1.5),
    box(5, 6, 2, 4, 0.5, 1.5),
    box(4.5, 7.5, 4, 6, 0, 2),
    box(4.5, 5.5, 6, 7.5, 0, 2),
    box(6.5, 7.5, 6, 7.5, 0, 2),
])

# Three stubby legs per side: out from the shell, then down.
LEGS = both_sides(lambda: [
    part
    for z in (-2.5, -0.5, 1.5)
    for part in (box(4, 6, 0, 1, z, z + 1), box(5, 6, -2, 0, z, z + 1))
])

MODEL = SHELL + EYES + CLAWS + LEGS


def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def hits(solid, o, d):
    """Does the line o + t*d touch the box? Slab test over the three axes."""
    _, lo, hi = solid
    t_near, t_far = -math.inf, math.inf
    for axis in range(3):
        if abs(d[axis]) < 1e-12:
            if not lo[axis] <= o[axis] <= hi[axis]:
                return False
            continue
        t1 = (lo[axis] - o[axis]) / d[axis]
        t2 = (hi[axis] - o[axis]) / d[axis]
        t_near = max(t_near, min(t1, t2))
        t_far = min(t_far, max(t1, t2))
    return t_near <= t_far


def ray(angle, X, Y):
    """The view ray through image point (X, Y), in model space for a crab
    turned by `angle` about its vertical axis."""
    # Camera: right = (1, 0, 0), up = (0, cos T, -sin T), looking along
    # (0, -sin T, -cos T), from far out in front.
    ct, st = math.cos(TILT), math.sin(TILT)
    o = (X, Y * ct + 100 * st, -Y * st + 100 * ct)
    d = (0.0, -st, -ct)
    # Turning the crab by +angle is turning the ray by -angle.
    ca, sa = math.cos(-angle), math.sin(-angle)
    rot = lambda p: (ca * p[0] + sa * p[2], p[1], -sa * p[0] + ca * p[2])
    return rot(o), rot(d)


def covered(angle, X, Y):
    o, d = ray(angle, X, Y)
    return any(hits(solid, o, d) for solid in MODEL)


def bounds(span=12.0, n=120):
    """Image-plane box that holds every frame, found on a coarse grid."""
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
    pad = 2 * span / n
    return min(xs) - pad, max(xs) + pad, min(ys) - pad, max(ys) + pad


def render():
    """Alpha (0..255) per pixel, one SIZE x SIZE grid per frame."""
    x0, x1, y0, y1 = bounds()
    scale = (SIZE - 2 * MARGIN) / max(x1 - x0, y1 - y0)   # px per model unit
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    frames = []
    for f in range(FRAMES):
        angle = 2 * math.pi * f / FRAMES
        alpha = []
        for py in range(SIZE):
            row = []
            for px in range(SIZE):
                hit = 0
                for sj in range(SUB):
                    for si in range(SUB):
                        X = cx + (px + (si + 0.5) / SUB - SIZE / 2) / scale
                        Y = cy - (py + (sj + 0.5) / SUB - SIZE / 2) / scale
                        hit += covered(angle, X, Y)
                row.append(round(255 * hit / (SUB * SUB)))
            alpha.append(row)
        frames.append(alpha)
    return frames


def png(width, height, pixel):
    """RGBA PNG bytes; pixel(x, y) -> (r, g, b, a)."""
    raw = b"".join(
        b"\x00" + b"".join(bytes(pixel(x, y)) for x in range(width)) for y in range(height))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def write_set(directory, ink, frames):
    os.makedirs(directory, exist_ok=True)
    for old in os.listdir(directory):
        if old.startswith("frame-") and old.endswith(".png"):
            os.remove(os.path.join(directory, old))
    for index, alpha in enumerate(frames):
        data = png(SIZE, SIZE, lambda x, y: (*ink, alpha[y][x]))
        with open(os.path.join(directory, "frame-%02d.png" % index), "wb") as f:
            f.write(data)


def write_preview(path, frames, zoom=5):
    """Every frame side by side, white on dark and black on light, for review."""
    cell, gap = SIZE * zoom, zoom * 3
    width = len(frames) * (cell + gap) + gap
    height = 2 * (cell + gap) + gap
    def pixel(x, y):
        band = 0 if y < cell + gap + gap // 2 else 1
        bg = (30, 30, 30) if band == 0 else (236, 236, 236)
        ink = INK["dark" if band == 0 else "light"]
        fy = y - gap - band * (cell + gap)
        index, fx = divmod(x - gap, cell + gap)
        if x < gap or fy < 0 or fy >= cell or fx >= cell or index >= len(frames):
            return (*bg, 255)
        a = frames[index][fy // zoom][fx // zoom] / 255
        return (*(round(bg[k] + (ink[k] - bg[k]) * a) for k in range(3)), 255)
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
