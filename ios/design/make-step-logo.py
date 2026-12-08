#!/usr/bin/env python3
"""Builds the STeP cube: Paul Rand's NeXT cube (public domain, NeXT_logo.svg)
with the letters swapped for S T e P.

Writes:
  StepLogo.svg  the cube on a transparent background (in-app brand mark)
  AppIcon.svg   the cube centered on a white 1024 x 1024 canvas (app icon)

The letters are drawn in "face space": 0-100 across the cube's top face, with
x running along the top row (N to e in the original) and y down the face.
Each letter fills a 42 x 42 box like the original's, with strokes as thick
as the original's (about 5.2 face units).
"""
import math
import re
from pathlib import Path

HERE = Path(__file__).parent
ORIGINAL = (HERE / "NeXT_logo.svg").read_text()

SIZE = 42.0       # letter box, in face units
STROKE = 5.2      # stroke thickness, in face units
H = STROKE / 2

# The top face (the original's first path) mapped from face space to the
# viewBox: origin at its top-left corner, x along the top row, y down the face.
FACE = "matrix(1.10153 -0.56997 0.58660 1.07156 10.1236 57.0039)"

# Letter slots, the same boxes the original's N, e, X and T fill, and their colors.
SLOTS = [
    ("S", 5, 5, "#f14729"),    # N
    ("T", 52, 5, "#fde012"),   # e
    ("e", 5, 53, "#17ae65"),   # X
    ("P", 52, 53, "#e1038c"),  # T
]


def n(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


def letter_t():
    s, mid = SIZE, SIZE / 2
    return (f"M0 0H{n(s)}V{n(STROKE)}H{n(mid + H)}V{n(s)}H{n(mid - H)}"
            f"V{n(STROKE)}H0Z")


def letter_p():
    s = SIZE
    bottom = s * 0.55               # bowl ends a little past halfway down
    r_out = bottom / 2
    r_in = r_out - STROKE
    x0 = s - r_out                  # where the bowl starts curving
    outer = (f"M0 0H{n(x0)}A{n(r_out)} {n(r_out)} 0 0 1 {n(x0)} {n(bottom)}"
             f"H{n(STROKE)}V{n(s)}H0Z")
    hole = (f"M{n(STROKE)} {n(STROKE)}V{n(bottom - STROKE)}H{n(x0)}"
            f"A{n(r_in)} {n(r_in)} 0 0 0 {n(x0)} {n(STROKE)}Z")
    return outer + hole


def letter_s():
    s = SIZE
    rc = (s / 2 - H) / 2            # centerline radius of each turn
    r_out, r_in = rc + H, rc - H
    left, right = rc + H, s - rc - H
    return (f"M{n(s)} 0H{n(left)}"
            f"A{n(r_out)} {n(r_out)} 0 0 0 {n(left)} {n(s / 2 + H)}"
            f"H{n(right)}A{n(r_in)} {n(r_in)} 0 0 1 {n(right)} {n(s - STROKE)}"
            f"H0V{n(s)}H{n(right)}"
            f"A{n(r_out)} {n(r_out)} 0 0 0 {n(right)} {n(s / 2 - H)}"
            f"H{n(left)}A{n(r_in)} {n(r_in)} 0 0 1 {n(left)} {n(STROKE)}"
            f"H{n(s)}Z")


def letter_e():
    s = SIZE
    c = s / 2
    r_out, r_in = c, c - STROKE
    gap = math.radians(40)          # the opening at the lower right
    ox, oy = c + r_out * math.cos(gap), c + r_out * math.sin(gap)
    ix, iy = c + r_in * math.cos(gap), c + r_in * math.sin(gap)
    ring = (f"M{n(ox)} {n(oy)}A{n(r_out)} {n(r_out)} 0 1 1 {n(s)} {n(c)}"
            f"L{n(c + r_in)} {n(c)}A{n(r_in)} {n(r_in)} 0 1 0 {n(ix)} {n(iy)}Z")
    bar = f"M{n(H)} {n(c - H)}H{n(s)}V{n(c + H)}H{n(H)}Z"
    return ring + bar


SHAPES = {"S": letter_s, "T": letter_t, "e": letter_e, "P": letter_p}

# The cube: the original's group transform and its three face paths, unchanged.
cube_group = re.search(r'<g transform="[^"]+">', ORIGINAL).group(0)
faces = re.findall(r'<path d="[^"]+"/>', ORIGINAL)
assert len(faces) == 3, "expected the three uncolored cube faces"

# P's bowl is a hole, so it needs evenodd; the e's crossbar overlaps its ring,
# which evenodd would cut out, so the rest use nonzero.
letters = "\n".join(
    f'  <path transform="translate({x} {y})" fill="{color}" '
    f'fill-rule="{"evenodd" if ch == "P" else "nonzero"}" d="{SHAPES[ch]()}"/>'
    for ch, x, y, color in SLOTS)

logo = (f"{cube_group}\n  " + "\n  ".join(faces) + "\n </g>\n"
        f' <g transform="{FACE}">\n{letters}\n </g>\n')

(HERE / "StepLogo.svg").write_text(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<svg version="1.1" viewBox="0 0 179.06 218.4" xmlns="http://www.w3.org/2000/svg">\n'
    f" {logo}</svg>\n")

# App icon: the cube 820 px tall, centered on white.
scale = 820 / 218.4
tx, ty = (1024 - 179.06 * scale) / 2, (1024 - 820) / 2
(HERE / "AppIcon.svg").write_text(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<svg version="1.1" width="1024" height="1024" viewBox="0 0 1024 1024" '
    'xmlns="http://www.w3.org/2000/svg">\n'
    ' <rect width="1024" height="1024" fill="#ffffff"/>\n'
    f' <g transform="translate({n(tx)} {n(ty)}) scale({n(scale)})">\n {logo} </g>\n'
    "</svg>\n")
print("wrote StepLogo.svg and AppIcon.svg")
