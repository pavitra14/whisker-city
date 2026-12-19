"""Build one playable slice of real Jabalpur for the game.

Reads:
  * Google Open Buildings 2.5D Temporal (2023) rasters: building presence and height, 0.5 m pixels
    (about 4 m effective detail). Licence CC BY 4.0 (we pick it over ODbL); cite Sirko et al. 2023.
  * Copernicus DEM GLO-30 for terrain.
  * (optional) an OpenStreetMap extract (.osm.pbf or Overpass JSON) for roads and names, when available.

Writes (into the Godot project's data/city/<name>/):
  * buildings.json  footprints (local metres, CCW rings) with heights and a seed for facade variation
  * terrain.bin     float32 heights, row-major, north row first; terrain.json describes the grid
  * mask.png        8-bit ground mask (0 open ground, 255 built-up) the terrain shader uses for streets
  * ATTRIBUTION.txt credits required by the data licences

Local frame: origin at the slice centre, +X east, -Z north, metres (Godot's convention). Heights are
metres above the slice's lowest terrain point, so the city sits near y = 0.

Usage:
  python build_slice.py --name wright_town --center 23.1706,79.9271 --size 1600 \
      --tiles tiles.txt --dem Copernicus_DSM_COG_10_N23_00_E079_00_DEM.tif --out ../../data/city
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from pyproj import Transformer
from rasterio import features
from rasterio.merge import merge
from rasterio.warp import Resampling, reproject
from rasterio.windows import from_bounds
from scipy import ndimage
from shapely.geometry import Polygon, shape
from shapely.validation import make_valid

sys.path.insert(0, str(Path(__file__).resolve().parent))
from geo import ensure_ccw  # noqa: E402

UTM = "EPSG:32644"  # UTM zone 44N covers Jabalpur
PRESENCE_THRESHOLD = 0.45
MIN_AREA_M2 = 14.0
SIMPLIFY_M = 0.9
HEIGHT_STEP_M = 3.0  # split footprints where the height changes by a storey or more
MIN_HEIGHT_M = 3.2
RECT_FILL = 0.72  # fill ratio above which an outline becomes a rectangle

ATTRIBUTION = """Map data used to build this part of the city:

Building presence and heights: Google Open Buildings 2.5D Temporal dataset (2023 edition), licensed CC BY 4.0.
  Sirko, W. et al. (2023), "High-Resolution Building and Road Detection from Sentinel-2", arXiv:2310.11622.
  Derived from Copernicus Sentinel-2 data.

Terrain: Copernicus DEM GLO-30. Produced using Copernicus WorldDEM-30 (c) DLR e.V. 2010-2014 and
  (c) Airbus Defence and Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA;
  all rights reserved.

Streets and names (when present): (c) OpenStreetMap contributors, available under the Open Database
  Licence (ODbL) 1.0, https://www.openstreetmap.org/copyright
"""


def read_buildings(tile_urls: list[str], bounds_utm: tuple[float, float, float, float], res: float):
    """Mosaic presence + height for the slice at `res` metres per pixel. Returns (presence, height, transform)."""
    os.environ.setdefault("CURL_CA_BUNDLE", "/root/.ccr/ca-bundle.crt")
    srcs = [rasterio.open("/vsicurl/" + u if u.startswith("http") else u) for u in tile_urls]
    try:
        mosaic, transform = merge(srcs, bounds=bounds_utm, res=res, indexes=[2, 3], resampling=Resampling.average)
    finally:
        for s in srcs:
            s.close()
    height, presence = mosaic[0], mosaic[1]
    return np.nan_to_num(presence), np.nan_to_num(height), transform


def footprints(presence: np.ndarray, height: np.ndarray, transform) -> list[tuple[Polygon, float]]:
    """Polygons of built-up pixels, split where the height steps by a storey, each with its height."""
    mask = presence >= PRESENCE_THRESHOLD
    mask = ndimage.binary_opening(mask, iterations=1)
    smooth_h = ndimage.median_filter(np.where(mask, height, 0), size=3)
    levels = np.where(mask, np.maximum(1, np.round(smooth_h / HEIGHT_STEP_M)), 0).astype(np.int32)
    out: list[tuple[Polygon, float]] = []
    for geom, value in features.shapes(levels, mask=levels > 0, transform=transform, connectivity=4):
        poly = make_valid(shape(geom))
        polys = [poly] if poly.geom_type == "Polygon" else [g for g in getattr(poly, "geoms", []) if g.geom_type == "Polygon"]
        for p in polys:
            if p.is_empty or p.area < MIN_AREA_M2:
                continue
            # Small courtyards are noise at 4 m effective detail; keep the outer ring only.
            p = regularise(Polygon(p.exterior))
            out.append((p, max(MIN_HEIGHT_M, float(value) * HEIGHT_STEP_M)))
    return out


def regularise(p: Polygon) -> Polygon:
    """Square up blobby raster outlines: real buildings here are mostly rectangles.

    A footprint that fills most of its minimum rotated rectangle becomes that rectangle; others are simplified.
    """
    rect = p.minimum_rotated_rectangle
    if rect.area > 0 and p.area / rect.area >= RECT_FILL:
        return rect
    q = p.simplify(SIMPLIFY_M * 1.6, preserve_topology=True)
    return q if q.is_valid and not q.is_empty else p


def terrain(dem_path: str, bounds_utm, res: float):
    """Terrain heights for the slice, resampled to `res` metres in UTM."""
    w = int(round((bounds_utm[2] - bounds_utm[0]) / res)) + 1
    h = int(round((bounds_utm[3] - bounds_utm[1]) / res)) + 1
    dst = np.zeros((h, w), np.float32)
    dst_transform = rasterio.transform.from_origin(bounds_utm[0] - res / 2, bounds_utm[3] + res / 2, res, res)
    with rasterio.open(dem_path) as src:
        reproject(rasterio.band(src, 1), dst, dst_transform=dst_transform, dst_crs=UTM, resampling=Resampling.cubic)
    return dst


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--name", required=True)
    ap.add_argument("--center", required=True, help="lat,lon")
    ap.add_argument("--size", type=float, default=1600.0, help="slice edge in metres")
    ap.add_argument("--tiles", required=True, help="text file of Open Buildings GeoTIFF URLs or paths")
    ap.add_argument("--dem", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--res", type=float, default=1.0, help="building raster resolution in metres")
    ap.add_argument("--terrain-res", type=float, default=8.0)
    a = ap.parse_args()

    lat, lon = (float(v) for v in a.center.split(","))
    to_utm = Transformer.from_crs("EPSG:4326", UTM, always_xy=True)
    cx, cy = to_utm.transform(lon, lat)
    half = a.size / 2
    bounds = (cx - half, cy - half, cx + half, cy + half)
    out = Path(a.out) / a.name
    out.mkdir(parents=True, exist_ok=True)

    print("reading building rasters ...", flush=True)
    tiles = [t for t in Path(a.tiles).read_text().split() if t]
    presence, height, transform = read_buildings(tiles, bounds, a.res)
    print("polygonising ...", flush=True)
    fps = footprints(presence, height, transform)

    print("terrain ...", flush=True)
    dem = terrain(a.dem, bounds, a.terrain_res)
    base = float(dem.min())

    def ground_at(x_utm: float, y_utm: float) -> float:
        col = (x_utm - bounds[0]) / a.terrain_res
        row = (bounds[3] - y_utm) / a.terrain_res
        r = min(max(int(round(row)), 0), dem.shape[0] - 1)
        c = min(max(int(round(col)), 0), dem.shape[1] - 1)
        return float(dem[r, c]) - base

    buildings = []
    for i, (p, h) in enumerate(fps):
        ring = [(round(x - cx, 2), round(-(y - cy), 2)) for x, y in p.exterior.coords]
        ring = ensure_ccw(ring)
        if len(ring) < 3:
            continue
        # Sit the building on the lowest terrain under its footprint so no wall floats.
        g = min(ground_at(x + cx, cy - z) for x, z in ring)
        buildings.append({"p": [c for pt in ring for c in pt], "h": round(h, 1), "g": round(g, 2), "s": (i * 2654435761) % 997})
    buildings.sort(key=lambda b: (b["p"][1], b["p"][0]))

    (out / "buildings.json").write_text(json.dumps({"crs": UTM, "center": [lat, lon], "center_utm": [cx, cy],
                                                     "size": a.size, "buildings": buildings}, separators=(",", ":")))
    (dem - base).astype("<f4").tofile(out / "terrain.bin")
    (out / "terrain.json").write_text(json.dumps({"width": dem.shape[1], "depth": dem.shape[0], "spacing": a.terrain_res,
                                                  "origin": [-half, -half], "base_m": base}, indent=1))
    built = ndimage.binary_dilation(presence >= PRESENCE_THRESHOLD, iterations=3)
    Image.fromarray((built * 255).astype(np.uint8)).resize((1024, 1024), Image.BILINEAR).save(out / "mask.png")
    (out / "ATTRIBUTION.txt").write_text(ATTRIBUTION)
    hs = [b["h"] for b in buildings]
    print(f"{len(buildings)} buildings, heights {min(hs):.1f}-{max(hs):.1f} m (median {sorted(hs)[len(hs)//2]:.1f}), "
          f"terrain {dem.min():.1f}-{dem.max():.1f} m", flush=True)


if __name__ == "__main__":
    main()
