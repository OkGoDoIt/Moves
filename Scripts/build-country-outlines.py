#!/usr/bin/env python3
"""Builds Moves/YearInReview/CountryOutlines.json: one stamp-ready outline per country.

    python3 -I Scripts/build-country-outlines.py <ne_10m_admin_0_countries.geojson> \
        Moves/YearInReview/CountryOutlines.json

Source: Natural Earth 10m admin-0 countries (public domain),
https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_admin_0_countries.geojson

The map borders Moves bundles are drawn for world maps and are far too coarse for a
country on its own (Singapore is nine points there). Each outline here is the country's
largest piece plus the pieces near it that are at least 2% of its area (so Japan keeps
its four islands and the US is its lower 48), squeezed by the cosine of its latitude so it
is not stretched sideways, scaled into a unit box, and simplified to 0.25% of that box.

Output: {"outlines": {"VN": {"w": 0.41, "h": 1.0, "rings": [[x, y, x, y, ...], ...]}}},
with y growing downward, as SwiftUI draws.
"""

import json
import math
import sys

TOLERANCE = 0.0025
NEIGHBOR_SHARE = 0.02
MAX_PIECES = 10


def code_of(properties):
    for key in ("ISO_A2_EH", "ISO_A2", "WB_A2"):
        value = properties.get(key)
        if value and value != "-99" and len(value) == 2:
            return value.upper()
    return None


def outer_rings(geometry):
    if geometry["type"] == "Polygon":
        return [geometry["coordinates"][0]]
    if geometry["type"] == "MultiPolygon":
        return [polygon[0] for polygon in geometry["coordinates"]]
    return []


def area(ring, squeeze):
    total = 0.0
    for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]):
        total += x1 * squeeze * y2 - x2 * squeeze * y1
    return abs(total) / 2


def bounds(ring):
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    return min(xs), min(ys), max(xs), max(ys)


def simplify(points, tolerance):
    """Douglas-Peucker on a closed ring."""
    if len(points) < 4:
        return points

    def distance(p, a, b):
        dx, dy = b[0] - a[0], b[1] - a[1]
        if dx == 0 and dy == 0:
            return math.hypot(p[0] - a[0], p[1] - a[1])
        t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy)))
        return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)

    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        worst, index = 0.0, None
        for i in range(first + 1, last):
            d = distance(points[i], points[first], points[last])
            if d > worst:
                worst, index = d, i
        if index is not None and worst > tolerance:
            keep[index] = True
            stack.append((first, index))
            stack.append((index, last))
    return [p for p, k in zip(points, keep) if k]


def outline(rings):
    middle = sum(sum(p[1] for p in r) / len(r) for r in rings[:1])
    squeeze = max(math.cos(math.radians(middle)), 0.2)
    rings = sorted(rings, key=lambda r: area(r, squeeze), reverse=True)
    main = rings[0]
    main_area = area(main, squeeze)
    x0, y0, x1, y1 = bounds(main)
    reach_x, reach_y = (x1 - x0) * 0.5 + 1, (y1 - y0) * 0.5 + 1
    kept = [main]
    for ring in rings[1:]:
        if len(kept) >= MAX_PIECES:
            break
        bx0, by0, bx1, by1 = bounds(ring)
        cx, cy = (bx0 + bx1) / 2, (by0 + by1) / 2
        near = x0 - reach_x <= cx <= x1 + reach_x and y0 - reach_y <= cy <= y1 + reach_y
        if near and area(ring, squeeze) > main_area * NEIGHBOR_SHARE:
            kept.append(ring)

    projected = [[(x * squeeze, -y) for x, y in ring] for ring in kept]
    xs = [p[0] for r in projected for p in r]
    ys = [p[1] for r in projected for p in r]
    min_x, min_y = min(xs), min(ys)
    span = max(max(xs) - min_x, max(ys) - min_y, 1e-9)
    width, height = (max(xs) - min_x) / span, (max(ys) - min_y) / span
    result = []
    for ring in projected:
        unit = [((x - min_x) / span, (y - min_y) / span) for x, y in ring]
        simple = simplify(unit, TOLERANCE)
        if len(simple) >= 4:
            result.append([round(v, 4) for p in simple for v in p])
    return {"w": round(width, 4), "h": round(height, 4), "rings": result}


def main():
    source, target = sys.argv[1], sys.argv[2]
    with open(source, encoding="utf-8") as handle:
        features = json.load(handle)["features"]
    pieces = {}
    for feature in features:
        code = code_of(feature["properties"])
        if not code or code == "AQ" or not feature.get("geometry"):
            continue
        pieces.setdefault(code, []).extend(r for r in outer_rings(feature["geometry"]) if len(r) >= 4)
    outlines = {code: outline(rings) for code, rings in sorted(pieces.items()) if rings}
    with open(target, "w", encoding="utf-8") as handle:
        json.dump({"version": 1, "source": "Natural Earth 10m admin-0 countries, public domain",
                   "outlines": outlines}, handle, separators=(",", ":"), sort_keys=True)
    print(f"{len(outlines)} outlines")


if __name__ == "__main__":
    main()
