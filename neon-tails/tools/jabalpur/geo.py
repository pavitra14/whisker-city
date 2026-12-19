"""Pure geometry helpers for the Jabalpur map pipeline (standard library only, so they run and test anywhere).

Coordinates: WGS84 degrees in, local metres out. The game's world frame is Godot's: +X east, +Y up, -Z north,
so a point north of the origin has a negative z. Distances use a local equirectangular projection around the
area's origin; over the ~8 km of central Jabalpur the error is well under a metre.
"""
from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Iterable, Sequence

EARTH_RADIUS_M = 6_371_008.8

Point = tuple[float, float]


@dataclass(frozen=True)
class Origin:
    """The world origin (lat, lon in degrees). Every local coordinate is metres from here."""

    lat: float
    lon: float

    def to_local(self, lat: float, lon: float) -> Point:
        """(lat, lon) -> (x east, z south) in metres, matching Godot's -Z-is-north convention."""
        k = math.pi / 180.0
        x = (lon - self.lon) * k * EARTH_RADIUS_M * math.cos(self.lat * k)
        north = (lat - self.lat) * k * EARTH_RADIUS_M
        return (x, -north)

    def to_geo(self, x: float, z: float) -> tuple[float, float]:
        """Inverse of to_local: (x, z) metres -> (lat, lon) degrees."""
        k = math.pi / 180.0
        lat = self.lat + (-z) / (k * EARTH_RADIUS_M)
        lon = self.lon + x / (k * EARTH_RADIUS_M * math.cos(self.lat * k))
        return (lat, lon)


def signed_area(poly: Sequence[Point]) -> float:
    """Shoelace area in the x/z plane. Positive means counter-clockwise when viewed from above (+Y)."""
    n = len(poly)
    if n < 3:
        return 0.0
    s = 0.0
    for i in range(n):
        x1, z1 = poly[i]
        x2, z2 = poly[(i + 1) % n]
        s += x1 * z2 - x2 * z1
    # z points south, so flip the sign to get the area as seen from above.
    return -s / 2.0


def close_ring(poly: Sequence[Point]) -> list[Point]:
    """Drop a repeated closing vertex, so rings are stored open."""
    pts = list(poly)
    if len(pts) > 1 and pts[0] == pts[-1]:
        pts.pop()
    return pts


def ensure_ccw(poly: Sequence[Point]) -> list[Point]:
    """Return the ring wound counter-clockwise seen from above (the winding Godot's extruder expects)."""
    pts = close_ring(poly)
    return pts if signed_area(pts) >= 0 else pts[::-1]


def centroid(poly: Sequence[Point]) -> Point:
    """Area centroid of a simple polygon (falls back to the vertex mean for degenerate rings)."""
    pts = close_ring(poly)
    a = 0.0
    cx = cz = 0.0
    n = len(pts)
    for i in range(n):
        x1, z1 = pts[i]
        x2, z2 = pts[(i + 1) % n]
        cross = x1 * z2 - x2 * z1
        a += cross
        cx += (x1 + x2) * cross
        cz += (z1 + z2) * cross
    if abs(a) < 1e-9:
        return (sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n)
    return (cx / (3 * a), cz / (3 * a))


def _perp_dist(p: Point, a: Point, b: Point) -> float:
    ax, az = a
    bx, bz = b
    px, pz = p
    dx, dz = bx - ax, bz - az
    if dx == 0 and dz == 0:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz)))
    return math.hypot(px - (ax + t * dx), pz - (az + t * dz))


def simplify(line: Sequence[Point], tolerance: float) -> list[Point]:
    """Douglas-Peucker simplification (iterative, so long roads can't hit the recursion limit)."""
    pts = list(line)
    if len(pts) < 3 or tolerance <= 0:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        best, idx = 0.0, -1
        for k in range(i + 1, j):
            d = _perp_dist(pts[k], pts[i], pts[j])
            if d > best:
                best, idx = d, k
        if idx >= 0 and best > tolerance:
            keep[idx] = True
            stack.append((i, idx))
            stack.append((idx, j))
    return [p for p, k in zip(pts, keep) if k]


def polyline_length(line: Iterable[Point]) -> float:
    """Total length of a polyline in metres."""
    total = 0.0
    prev: Point | None = None
    for p in line:
        if prev is not None:
            total += math.hypot(p[0] - prev[0], p[1] - prev[1])
        prev = p
    return total


def bbox_of(points: Iterable[Point]) -> tuple[float, float, float, float]:
    """(min_x, min_z, max_x, max_z) of a point set."""
    xs: list[float] = []
    zs: list[float] = []
    for x, z in points:
        xs.append(x)
        zs.append(z)
    return (min(xs), min(zs), max(xs), max(zs))
