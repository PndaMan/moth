"""Draws the pixel moth: app icon (light, dark, tinted) and the Control Center symbol.

Run: python3 tools/art/icons.py    (needs Pillow)
"""
import json
from pathlib import Path

from PIL import Image

PX = [
    "..a..........a..", "...a........a...", "....a......a....", ".....a.aa.a.....",
    "www...abba...www", "wwwww.abba.wwwww", "wwowwwabbawwwoww", "wooowwabbawwooow",
    "wwowwwabbawwwoww", ".wwwwwabbawwwww.", "..wwwwabbawwww..", "...hhhabbahhh...",
    "..hhhhabbahhhh..", "..hhhh.aa.hhhh..", "...hh..aa..hh...",
]
COLORS = {"a": "#8bd450", "b": "#d7f5a6", "w": "#f4f4ec", "o": "#ff5d3b", "h": "#a9a99c"}
# One colour is all a tinted icon gets, so depth has to come from brightness.
GREYS = {"a": "#c4c4c4", "b": "#ffffff", "w": "#f0f0f0", "o": "#4a4a4a", "h": "#8c8c8c"}

ASSETS = Path(__file__).resolve().parents[2] / "App/Assets.xcassets"
COLS, ROWS = len(PX[0]), len(PX)


def icon(palette, background, size=1024, cell=50):
    image = Image.new("RGBA", (size, size), background or (0, 0, 0, 0))
    left, top = (size - COLS * cell) // 2, (size - ROWS * cell) // 2
    for y, row in enumerate(PX):
        for x, c in enumerate(row):
            if c != ".":
                image.paste(palette[c], (left + x * cell, top + y * cell, left + (x + 1) * cell, top + (y + 1) * cell))
    return image if background is None else image.convert("RGB")


def outline(filled):
    """Trace the edges of a set of cells, so neighbours join with no hairline between them."""
    edges = {}
    for x, y in filled:
        for (dx, dy), a, b in [((0, -1), (x, y), (x + 1, y)), ((1, 0), (x + 1, y), (x + 1, y + 1)),
                               ((0, 1), (x + 1, y + 1), (x, y + 1)), ((-1, 0), (x, y + 1), (x, y))]:
            if (x + dx, y + dy) not in filled:
                edges.setdefault(a, []).append(b)
    loops = []
    while edges:
        start = next(iter(edges))
        loop, at, came = [start], start, None
        while True:
            options = edges[at]
            # Where two cells touch at a corner, turn right so they stay two shapes.
            nxt = options[0]
            if came and len(options) > 1:
                turn = lambda b: came[0] * (b[1] - at[1]) - came[1] * (b[0] - at[0])
                nxt = max(options, key=turn)
            options.remove(nxt)
            if not options:
                del edges[at]
            came, at = (nxt[0] - at[0], nxt[1] - at[1]), nxt
            if at == start:
                break
            loop.append(at)
        corners = [p for i, p in enumerate(loop)
                   if not (loop[i - 1][0] == p[0] == loop[(i + 1) % len(loop)][0]
                           or loop[i - 1][1] == p[1] == loop[(i + 1) % len(loop)][1])]
        loops.append(corners)
    return loops


def symbol():
    """A custom SF Symbol. Control Center only draws symbols, never a colour picture."""
    # The dark green sides of the body become gaps, or wings and body would melt into one blob.
    filled = {(x, y) for y, row in enumerate(PX) for x, c in enumerate(row)
              if c not in ".o" and not (y >= 4 and x in (6, 9))}
    loops = outline(filled)
    guides, shapes = [], []
    for scale, base, factor in [("S", 696.0, .79), ("M", 1126.0, 1.0), ("L", 1556.0, 1.28)]:
        cap = base - 70.459
        cell = 6.2 * factor
        left, top = 1650 - COLS * cell / 2, (base + cap) / 2 - ROWS * cell / 2
        d = " ".join("M" + " L".join(f"{left + x * cell:.3f} {top + y * cell:.3f}" for x, y in loop) + " Z" for loop in loops)
        shapes.append(f'<g id="Regular-{scale}"><path class="monochrome-0 multicolor-0:tintColor hierarchical-0:primary" d="{d}"/></g>')
        line = 'style="fill:none;stroke:#27AAE1;stroke-width:0.5"'
        guides += [f'<line id="Baseline-{scale}" {line} x1="263" x2="3036" y1="{base}" y2="{base}"/>',
                   f'<line id="Capline-{scale}" {line} x1="263" x2="3036" y1="{cap:.3f}" y2="{cap:.3f}"/>']
        for side, x in [("left", left - 6), ("right", left + COLS * cell + 6)]:
            guides.append(f'<line id="{side}-margin-Regular-{scale}" style="fill:none;stroke:#00AEEF;stroke-width:0.5" '
                          f'x1="{x:.3f}" x2="{x:.3f}" y1="{cap - 24.756:.3f}" y2="{base + 24.119:.3f}"/>')
    return ('<?xml version="1.0" encoding="UTF-8"?>\n<svg xmlns="http://www.w3.org/2000/svg" version="1.1" width="3300" height="2200">\n'
            '<g id="Notes"><rect id="artboard" x="0" y="0" width="3300" height="2200" style="fill:white;opacity:1"/>'
            '<text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;text-anchor:end" '
            'transform="matrix(1 0 0 1 3036 1933)">Template v.3.0</text></g>\n'
            f'<g id="Guides">{"".join(guides)}</g>\n<g id="Symbols">{"".join(shapes)}</g>\n</svg>\n')


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n" if isinstance(data, dict) else data)


if __name__ == "__main__":
    info = {"author": "xcode", "version": 1}
    write(ASSETS / "Contents.json", {"info": info})
    app = ASSETS / "AppIcon.appiconset"
    images = []
    for name, art, look in [("icon", icon(COLORS, "#1d1d1b"), None),
                            ("icon-dark", icon(COLORS, None), "dark"),
                            ("icon-tinted", icon(GREYS, "#000000"), "tinted")]:
        app.mkdir(parents=True, exist_ok=True)
        art.save(app / f"{name}.png", optimize=True)
        entry = {"filename": f"{name}.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
        if look:
            entry["appearances"] = [{"appearance": "luminosity", "value": look}]
        images.append(entry)
    write(app / "Contents.json", {"images": images, "info": info})
    mark = ASSETS / "moth.symbol.symbolset"
    write(mark / "moth.svg", symbol())
    write(mark / "Contents.json", {"info": info, "symbols": [{"filename": "moth.svg", "idiom": "universal"}]})
    write(ASSETS / "AccentColor.colorset/Contents.json", {"info": info, "colors": [{"idiom": "universal", "color": {
        "color-space": "srgb", "components": {"red": "0x9B", "green": "0xE1", "blue": "0x5D", "alpha": "1.000"}}}]})
