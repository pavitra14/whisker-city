"""Rules that turn OpenStreetMap tags into game data: road widths and lanes, building heights, ground types.

Standard library only. Numbers follow Indian practice where it matters: traffic keeps LEFT, and a lane is
3.5 m wide (Indian Roads Congress standard for urban roads), narrower in old-city lanes.
"""
from __future__ import annotations

import re
from typing import Mapping

TRAFFIC_SIDE = "left"
LANE_WIDTH_M = 3.5
METRES_PER_STOREY = 3.2
# Ground floor of a shop-house is taller than the floors above it.
GROUND_FLOOR_EXTRA_M = 0.8

# highway class -> (default lanes in total, lane width m, footpath width m each side, drivable)
ROAD_CLASSES: dict[str, tuple[int, float, float, bool]] = {
    "motorway": (4, 3.5, 0.0, True),
    "trunk": (4, 3.5, 2.0, True),
    "primary": (4, 3.5, 2.0, True),
    "secondary": (2, 3.5, 1.8, True),
    "tertiary": (2, 3.25, 1.5, True),
    "unclassified": (2, 3.0, 1.2, True),
    "residential": (2, 3.0, 1.2, True),
    "living_street": (1, 3.0, 0.0, True),
    "service": (1, 3.0, 0.0, True),
    "track": (1, 2.8, 0.0, True),
    "pedestrian": (1, 4.0, 0.0, False),
    "footway": (1, 2.0, 0.0, False),
    "path": (1, 1.5, 0.0, False),
    "steps": (1, 2.0, 0.0, False),
}
for _base in ("motorway", "trunk", "primary", "secondary", "tertiary"):
    ROAD_CLASSES[f"{_base}_link"] = (1, ROAD_CLASSES[_base][1], 0.0, True)

# Typical storeys when OSM and the satellite heights say nothing, by building tag.
DEFAULT_STOREYS: dict[str, int] = {
    "house": 2,
    "detached": 2,
    "residential": 3,
    "apartments": 5,
    "commercial": 3,
    "retail": 2,
    "office": 5,
    "hospital": 4,
    "school": 2,
    "college": 3,
    "university": 3,
    "hotel": 5,
    "temple": 2,
    "mosque": 2,
    "church": 2,
    "train_station": 2,
    "industrial": 2,
    "warehouse": 1,
    "garage": 1,
    "shed": 1,
    "hut": 1,
    "roof": 1,
}
FALLBACK_STOREYS = 2

_NUMBER = re.compile(r"[-+]?\d+(?:\.\d+)?")


def parse_number(value: str | None) -> float | None:
    """First number in an OSM value ('12 m', '3;4', '7.5') or None. Feet are converted ('30 ft', "30'")."""
    if not value:
        return None
    m = _NUMBER.search(value)
    if not m:
        return None
    n = float(m.group(0))
    if "ft" in value or "'" in value:
        n *= 0.3048
    return n


def road_profile(tags: Mapping[str, str]) -> dict[str, float | int | bool | str] | None:
    """Width, lanes and kind of a highway way, or None if the way isn't something the game draws."""
    hw = tags.get("highway")
    if hw is None or hw not in ROAD_CLASSES:
        return None
    lanes_default, lane_w, foot_w, drivable = ROAD_CLASSES[hw]
    lanes = parse_number(tags.get("lanes"))
    lane_count = int(lanes) if lanes and lanes > 0 else lanes_default
    oneway = tags.get("oneway") in ("yes", "1", "true", "-1") or hw.endswith("_link") or tags.get("junction") == "roundabout"
    width = parse_number(tags.get("width"))
    carriage = width if width and width > 1.0 else lane_count * lane_w
    if tags.get("sidewalk") in ("no", "none"):
        foot_w = 0.0
    return {
        "kind": hw,
        "lanes": lane_count,
        "width": round(carriage, 2),
        "footpath": foot_w,
        "oneway": bool(oneway),
        "reverse": tags.get("oneway") == "-1",
        "drivable": drivable,
        "surface": tags.get("surface", "asphalt" if drivable else "paving_stones"),
        "bridge": tags.get("bridge") not in (None, "no"),
        "tunnel": tags.get("tunnel") not in (None, "no"),
        "layer": int(parse_number(tags.get("layer")) or 0),
        "name": tags.get("name", ""),
    }


def building_height(tags: Mapping[str, str], satellite_height: float | None = None) -> tuple[float, str]:
    """Height in metres and where it came from: 'osm:height', 'osm:levels', 'satellite' or 'default'.

    OSM's explicit height wins, then its storey count, then the Open Buildings 2.5D estimate, then a default
    by building type. Satellite heights under 2.5 m are treated as noise.
    """
    h = parse_number(tags.get("height"))
    if h and h > 1.0:
        return (h, "osm:height")
    levels = parse_number(tags.get("building:levels"))
    if levels and levels > 0:
        roof = parse_number(tags.get("roof:levels")) or 0.0
        return ((levels + roof) * METRES_PER_STOREY + GROUND_FLOOR_EXTRA_M, "osm:levels")
    if satellite_height is not None and satellite_height >= 2.5:
        return (round(satellite_height, 1), "satellite")
    storeys = DEFAULT_STOREYS.get(tags.get("building", ""), FALLBACK_STOREYS)
    return (storeys * METRES_PER_STOREY + GROUND_FLOOR_EXTRA_M, "default")


def ground_kind(tags: Mapping[str, str]) -> str | None:
    """Ground cover for an area: water, grass, trees, sand, rock, paved, farmland, or None to skip."""
    if tags.get("natural") == "water" or tags.get("water") or tags.get("landuse") in ("reservoir", "basin"):
        return "water"
    if tags.get("waterway") == "riverbank":
        return "water"
    lu = tags.get("landuse") or tags.get("leisure") or tags.get("natural")
    table = {
        "grass": "grass",
        "park": "grass",
        "garden": "grass",
        "pitch": "grass",
        "recreation_ground": "grass",
        "meadow": "grass",
        "village_green": "grass",
        "cemetery": "grass",
        "forest": "trees",
        "wood": "trees",
        "scrub": "trees",
        "orchard": "trees",
        "farmland": "farmland",
        "sand": "sand",
        "beach": "sand",
        "bare_rock": "rock",
        "cliff": "rock",
        "parking": "paved",
        "marketplace": "paved",
    }
    return table.get(lu or "")


def is_landmark(tags: Mapping[str, str]) -> bool:
    """Points worth a hand-made model or a story beat (forts, temples, stations, fountains, lakes)."""
    if not tags.get("name"):
        return False
    return (
        tags.get("historic") is not None
        or tags.get("tourism") in ("attraction", "viewpoint", "museum")
        or tags.get("amenity") in ("place_of_worship", "fountain", "marketplace", "bus_station", "hospital")
        or tags.get("railway") == "station"
        or tags.get("place") in ("suburb", "neighbourhood", "quarter")
    )
