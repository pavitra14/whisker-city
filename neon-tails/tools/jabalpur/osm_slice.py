"""Add OpenStreetMap streets, names and footprints to a slice made by build_slice.py.

Reads an OpenStreetMap XML export (.osm) and the slice's buildings.json, and writes into the same folder:
  * roads.json      every drivable road and footpath: local-metre polyline, width, lanes, footpath, name
  * places.json     named points: neighbourhoods, temples, markets, stations, shops, landmarks
  * areas.json      water, parks and other ground cover polygons
  * buildings.json  rewritten: Open Buildings outlines clipped back from the carriageways (the satellite
                    outlines spill into narrow streets), OSM's own outlines added where it has them, and
                    OSM storey counts used for height where present.

OpenStreetMap data (c) OpenStreetMap contributors, ODbL 1.0.

Usage: python osm_slice.py --slice ../../data/city/wright_town --osm map.osm
"""
from __future__ import annotations

import argparse
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from shapely.geometry import LineString, Polygon, box
from shapely.ops import unary_union
from shapely.strtree import STRtree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from geo import Origin, ensure_ccw, simplify  # noqa: E402
from rules import building_height, ground_kind, is_landmark, road_profile  # noqa: E402


def load_osm(path: str):
    nodes: dict[str, tuple[float, float, dict]] = {}
    ways: list[tuple[list[str], dict]] = []
    for _, el in ET.iterparse(path, events=("end",)):
        if el.tag == "node":
            tags = {t.get("k"): t.get("v") for t in el.findall("tag")}
            nodes[el.get("id")] = (float(el.get("lat")), float(el.get("lon")), tags)
            el.clear()
        elif el.tag == "way":
            refs = [nd.get("ref") for nd in el.findall("nd")]
            tags = {t.get("k"): t.get("v") for t in el.findall("tag")}
            ways.append((refs, tags))
            el.clear()
    return nodes, ways


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--slice", required=True)
    ap.add_argument("--osm", required=True)
    a = ap.parse_args()
    sdir = Path(a.slice)
    bdata = json.loads((sdir / "buildings.json").read_text())
    lat0, lon0 = bdata["center"]
    half = bdata["size"] / 2
    origin = Origin(lat0, lon0)
    frame = box(-half, -half, half, half)

    nodes, ways = load_osm(a.osm)

    def local(ref: str):
        n = nodes.get(ref)
        return origin.to_local(n[0], n[1]) if n else None

    roads, areas, osm_buildings = [], [], []
    for refs, tags in ways:
        pts = [p for p in (local(r) for r in refs) if p is not None]
        if len(pts) < 2:
            continue
        prof = road_profile(tags)
        if prof is not None:
            line = LineString(pts).intersection(frame)
            for part in getattr(line, "geoms", [line]):
                if part.is_empty or part.length < 2.0 or part.geom_type != "LineString":
                    continue
                coords = simplify([(round(x, 2), round(z, 2)) for x, z in part.coords], 0.3)
                roads.append({**prof, "p": [c for xz in coords for c in xz]})
            continue
        closed = refs[0] == refs[-1] and len(pts) >= 4
        if closed and "building" in tags:
            poly = Polygon(pts)
            if poly.is_valid and poly.intersects(frame):
                osm_buildings.append((poly, tags))
            continue
        kind = ground_kind(tags)
        if closed and kind:
            poly = Polygon(pts).intersection(frame)
            if not poly.is_empty and poly.geom_type == "Polygon":
                ring = ensure_ccw([(round(x, 2), round(z, 2)) for x, z in poly.exterior.coords])
                areas.append({"kind": kind, "name": tags.get("name", ""), "p": [c for xz in ring for c in xz]})

    places = []
    for nid, (lat, lon, tags) in nodes.items():
        if not tags or not is_landmark(tags) and not tags.get("shop") and not tags.get("amenity"):
            continue
        x, z = origin.to_local(lat, lon)
        if abs(x) > half or abs(z) > half or not tags.get("name"):
            continue
        kind = tags.get("place") or tags.get("historic") or tags.get("amenity") or tags.get("shop") or tags.get("tourism") or "poi"
        places.append({"name": tags["name"], "name_hi": tags.get("name:hi", ""), "kind": kind, "at": [round(x, 1), round(z, 1)]})

    # Clip satellite outlines back from carriageways (half width + 0.5 m).
    carriage = unary_union([LineString([(r["p"][i], r["p"][i + 1]) for i in range(0, len(r["p"]), 2)])
                            .buffer(r["width"] / 2 + 0.5, cap_style=2) for r in roads if r["drivable"]])
    kept = []
    for b in bdata["buildings"]:
        poly = Polygon([(b["p"][i], b["p"][i + 1]) for i in range(0, len(b["p"]), 2)])
        if not poly.is_valid:
            poly = poly.buffer(0)
        cut = poly.difference(carriage)
        parts = [g for g in getattr(cut, "geoms", [cut]) if g.geom_type == "Polygon" and g.area >= 12.0]
        for g in parts:
            ring = ensure_ccw([(round(x, 2), round(z, 2)) for x, z in g.simplify(0.4).exterior.coords])
            if len(ring) >= 3:
                kept.append({**b, "p": [c for xz in ring for c in xz]})
    # OSM outlines replace overlapping satellite ones (they are surveyed or traced by hand).
    if osm_buildings:
        tree = STRtree([Polygon([(b["p"][i], b["p"][i + 1]) for i in range(0, len(b["p"]), 2)]) for b in kept])
        drop: set[int] = set()
        for poly, tags in osm_buildings:
            hits = [i for i in tree.query(poly) if tree.geometries[i].intersection(poly).area > 0.4 * tree.geometries[i].area]
            sat_h = max((kept[i]["h"] for i in hits), default=None)
            g = min((kept[i]["g"] for i in hits), default=0.0)
            drop.update(hits)
            h, _ = building_height(tags, sat_h)
            ring = ensure_ccw([(round(x, 2), round(z, 2)) for x, z in poly.exterior.coords])
            kept.append({"p": [c for xz in ring for c in xz], "h": round(h, 1), "g": g, "s": abs(hash(tags.get("name", str(ring[0])))) % 997,
                         "name": tags.get("name", ""), "osm": True})
        kept = [b for i, b in enumerate(kept) if i not in drop]

    bdata["buildings"] = kept
    (sdir / "buildings.json").write_text(json.dumps(bdata, separators=(",", ":")))
    (sdir / "roads.json").write_text(json.dumps({"traffic": "left", "roads": roads}, separators=(",", ":")))
    (sdir / "places.json").write_text(json.dumps(places, ensure_ascii=False, indent=0))
    (sdir / "areas.json").write_text(json.dumps(areas, separators=(",", ":")))
    print(f"roads {len(roads)}, places {len(places)}, areas {len(areas)}, osm buildings {len(osm_buildings)}, buildings now {len(kept)}")


if __name__ == "__main__":
    main()
