#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["fonttools>=4.40", "skia-pathops>=0.8"]
# ///
"""
font_trace.py: a font, as letters to trace.

hand_font.py goes one way: a hand you drew becomes a font. This goes the
other: a font somebody else drew becomes a sheet of pale letters, one for
each character the drawing page asks for, to be traced over with your own
pen. What you keep is your ink, in your stroke order and your direction,
so it is still a hand and not a font: the pen writes it stroke by stroke,
each letter nudged a little differently, like any other hand.

    uv run Tools/font_trace.py Caveat.ttf -o App/HandkitApp/caveat-outlines.json
    python3 Tools/font_trace.py Caveat.ttf -o outlines.json --sheet outlines.png

(Needs fonttools and skia-pathops: pip install fonttools skia-pathops.
--sheet also needs Pillow.)

What comes out is shaped like a hand.json, so HandEditor can read it with
`Hand(contentsOf:)` and take it as `trace:`. But its strokes are not pen
strokes: each is one closed outline of the letter (an "o" has two, the
outside and the hole), and the drawing page fills them, pale, under the
square's ruled lines. Never give it to the pen: it would draw the outlines.

Sizes. The font's x-height (the height of its "x") becomes one x-height,
the unit a hand is measured in, so the pale letter sits on the square's
baseline and fills its middle line exactly as your own letters will. Each
letter starts at x = 0 at the left edge of its ink, as a drawn one does.

Which characters: the list the drawing page asks for (HandEditor.characters,
read out of Sources/HandKit/HandEditor.swift so the two cannot drift), less
any the font has no drawing for. A variable font is read at its default
instance (Caveat's is its regular weight).

Where a font's strokes cross (a "k", an "x", a "#"), its outlines often lie
over each other. They are merged into one first, so the page can fill them
with the even-odd rule (a hole inside an outline stays a hole) without
leaving a pinhole wherever two strokes cross.

Mind the license. Tracing a font is making something from it. Fonts under
the SIL Open Font License (most of Google Fonts, Caveat among them) allow
it; keep the font's OFL.txt beside the outlines when they ship in an app.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
EDITOR = ROOT / "Sources/HandKit/HandEditor.swift"

# How many straight pieces each curve of the outline is cut into. The square is
# at most a few hundred points across, so this is smooth to the eye.
CURVE_STEPS = 8


def characters() -> list[str]:
    """The characters the drawing page asks for, in its order, read from the Swift source."""
    source = EDITOR.read_text(encoding="utf-8")
    found = re.search(r'Array\("((?:[^"\\]|\\.)*)"\)', source)
    if not found:
        sys.exit(f"Could not find the list of characters in {EDITOR}")
    # The Swift literal escapes a backslash and a quote; nothing else in it is escaped.
    return list(found.group(1).replace('\\\\', '\\').replace('\\"', '"'))


class Outline(BasePen):
    """Collects a glyph's contours as lists of points, with its curves cut into straight pieces."""

    def __init__(self, glyph_set):
        super().__init__(glyph_set)
        self.contours: list[list[tuple[float, float]]] = []
        self.current: list[tuple[float, float]] = []

    def _moveTo(self, point):
        self._close()
        self.current = [point]

    def _lineTo(self, point):
        self.current.append(point)

    def _curveToOne(self, one, two, three):
        start = self.current[-1]
        for step in range(1, CURVE_STEPS + 1):
            t = step / CURVE_STEPS
            u = 1 - t
            self.current.append((
                u**3 * start[0] + 3 * u * u * t * one[0] + 3 * u * t * t * two[0] + t**3 * three[0],
                u**3 * start[1] + 3 * u * u * t * one[1] + 3 * u * t * t * two[1] + t**3 * three[1],
            ))

    def _qCurveToOne(self, one, two):
        start = self.current[-1]
        for step in range(1, CURVE_STEPS + 1):
            t = step / CURVE_STEPS
            u = 1 - t
            self.current.append((
                u * u * start[0] + 2 * u * t * one[0] + t * t * two[0],
                u * u * start[1] + 2 * u * t * one[1] + t * t * two[1],
            ))

    def _closePath(self):
        self._close()

    def _endPath(self):
        self._close()

    def _close(self):
        if len(self.current) > 2:
            # Closed by going back to the first point, so a plain stroke of it would close too.
            if self.current[0] != self.current[-1]:
                self.current.append(self.current[0])
            self.contours.append(self.current)
        self.current = []


def x_height(font: TTFont) -> float:
    """The font's x-height in its own units: the OS/2 table's, or else the top of its "x"."""
    said = getattr(font["OS/2"], "sxHeight", 0) or 0
    if said > 0:
        return float(said)
    glyph_set = font.getGlyphSet()
    pen = BoundsPen(glyph_set)
    glyph_set[font.getBestCmap()[ord("x")]].draw(pen)
    return float(pen.bounds[3])


def outlines(font_path: Path) -> dict:
    font = TTFont(font_path)
    if "fvar" in font:
        # A variable font: its default instance, as plain outlines.
        from fontTools.varLib.instancer import instantiateVariableFont
        font = instantiateVariableFont(font, {axis.axisTag: axis.defaultValue for axis in font["fvar"].axes})
    # Strokes that cross, merged into one outline (see above).
    from fontTools.ttLib.removeOverlaps import removeOverlaps
    removeOverlaps(font)
    glyph_set = font.getGlyphSet()
    cmap = font.getBestCmap()
    unit = x_height(font)

    def r(value: float) -> float:
        return round(value, 3)

    glyphs: dict[str, list[dict]] = {}
    for character in characters():
        name = cmap.get(ord(character))
        if name is None:
            continue
        pen = Outline(glyph_set)
        glyph_set[name].draw(pen)
        if not pen.contours:
            continue
        xs = [x for contour in pen.contours for x, _ in contour]
        left, right = min(xs), max(xs)
        strokes = [
            # In x-heights, from the left edge of the ink, y growing downward from the baseline.
            [value for x, y in contour for value in (r((x - left) / unit), r(-y / unit))]
            for contour in pen.contours
        ]
        glyphs[character] = [{"strokes": strokes, "advance": r((right - left) / unit)}]
    return {"glyphs": glyphs}


def sheet(hand: dict, path: Path) -> None:
    """Every letter on one picture, filled as the drawing page fills it, to look at without building the app."""
    from PIL import Image, ImageDraw

    unit, per_row = 60, 16
    keys = list(hand["glyphs"])
    rows = (len(keys) + per_row - 1) // per_row
    cell = int(unit * 3.2)
    image = Image.new("RGB", (per_row * cell, rows * cell), (250, 246, 238))
    draw = ImageDraw.Draw(image)
    for number, key in enumerate(keys):
        glyph = hand["glyphs"][key][0]
        cx, cy = (number % per_row) * cell, (number // per_row) * cell
        base = cy + int(cell * 0.66)
        draw.line((cx, base, cx + cell, base), fill=(200, 215, 230))
        draw.line((cx, base - unit, cx + cell, base - unit), fill=(230, 225, 215))
        left = cx + (cell - glyph["advance"] * unit) / 2
        # Even-odd, as the page fills it: a hole drawn inside an outline stays a hole.
        mask = Image.new("1", image.size, 0)
        for stroke in glyph["strokes"]:
            points = [(left + stroke[i] * unit, base + stroke[i + 1] * unit) for i in range(0, len(stroke), 2)]
            layer = Image.new("1", image.size, 0)
            ImageDraw.Draw(layer).polygon(points, fill=1)
            mask = Image.frombytes("1", image.size, bytes(a ^ b for a, b in zip(mask.tobytes(), layer.tobytes())))
        image.paste((205, 200, 190), mask=mask)
        draw.text((cx + 6, cy + 4), key, fill=(150, 140, 130))
    image.save(path)


def main() -> None:
    parser = argparse.ArgumentParser(description="Turn a font into pale letters to trace on HandKit's drawing page.")
    parser.add_argument("font", type=Path, help="a .ttf or .otf")
    parser.add_argument("-o", "--output", type=Path, help="where to write the outlines (default: next to the font, .json)")
    parser.add_argument("--sheet", type=Path, help="also draw every letter on one PNG, to look at")
    args = parser.parse_args()

    hand = outlines(args.font)
    output = args.output or args.font.with_suffix(".json")
    # Compact, and the same bytes every time for the same font, so the file can be committed.
    output.write_text(json.dumps(hand, ensure_ascii=False, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
    asked = characters()
    missing = [c for c in asked if c not in hand["glyphs"]]
    print(f"{output}: {len(hand['glyphs'])} of {len(asked)} characters" + (f" (the font has no {' '.join(missing)})" if missing else ""))
    if args.sheet:
        sheet(hand, args.sheet)
        print(args.sheet)


if __name__ == "__main__":
    main()
