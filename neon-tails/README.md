# Whisker City: Neon Tails

A photoreal open-world crime game set in a near-future Jabalpur, built in **Godot 4.8** from real map data.
It lives beside the original browser game (the Babylon.js project in the repo root), which keeps working as it is.

Design, story and progress: the "Neon Tails" design doc and the Visuals page in the project's Notion.

## Run it

```bash
godot --path neon-tails                # play (Forward+ renderer, needs Vulkan)
# photo tool, used for the screenshots:
godot --path neon-tails -- shot=/tmp/a.png cam=-208,1.7,272 look=-171,4,287 hour=22.5 rain=0.85 frames=40
```

Without a graphics card (CI, cloud): Mesa's software Vulkan driver works, slowly:
`VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a godot --path neon-tails -- ...`

## Layout

```
data/city/<slice>/       a slice of Jabalpur: buildings.json, terrain.bin/.json, mask.png, ATTRIBUTION.txt
data/story/              campaign data (acts, missions, dialogue)
scripts/world/           city_builder (terrain + buildings), atmosphere (sky, sun, fog, rain, film look),
                         street_life (signs, lamps, wires, holograms), props (water tanks, AC units, dishes)
scripts/story/           the campaign runner (autoload "Story")
scripts/autoload/        Events (game-wide signals), Controls (input bindings)
shaders/                 facade, ground, hologram
assets/materials/        scanned PBR materials (CC0)
tools/jabalpur/          the Python map pipeline that makes data/city/
```

## Rebuilding a city slice

```bash
python -m venv .venv && .venv/bin/pip install rasterio shapely pyproj numpy scipy pillow
cd tools/jabalpur
.venv/bin/python build_slice.py --name wright_town --center 23.1706,79.9271 --size 1600 \
  --tiles tiles_jabalpur_2023.txt --dem Copernicus_DSM_COG_10_N23_00_E079_00_DEM.tif --out ../../data/city
```

The DEM tile comes from `https://copernicus-dem-30m.s3.amazonaws.com/` (tile N23 E079).

## Credits and licences

- Building presence and heights: Google Open Buildings 2.5D Temporal (2023), CC BY 4.0.
  Sirko, W. et al. (2023), "High-Resolution Building and Road Detection from Sentinel-2", arXiv:2310.11622.
  Derived from Copernicus Sentinel-2 data.
- Terrain: Copernicus DEM GLO-30. Produced using Copernicus WorldDEM-30 (c) DLR e.V. 2010-2014 and
  (c) Airbus Defence and Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA; all rights reserved.
- Streets, footpath widths and some building outlines: (c) OpenStreetMap contributors, ODbL 1.0
  (openstreetmap.org/copyright). `data/city/*/roads.json`, `places.json` and `areas.json` are derived from it.
- Materials: Poly Haven (polyhaven.com), CC0: asphalt_02, beige_wall_001, concrete_floor_worn_001, brown_mud_dry.
- Scanned props: Poly Haven, CC0: modular_electricity_poles, rollershutter_door, exterior_aircon_unit, covered_car,
  plastic_monobloc_chair_01, plastic_crate_01, small_lpg_tank, trashbag, cardboard_box_01, potted_plant_02,
  old_tyre, metal_trash_can, wooden_crate_01, utility_box_01 (and street_lamp_01, mounted_fluorescent_lights,
  modular_electric_cables, kept for later) in `assets/props/`.
- Car body: "Car Concept" from the Khronos glTF Sample Assets, CC BY 4.0 (github.com/KhronosGroup/glTF-Sample-Assets),
  itself built from a public-domain (CC0) model by Unity Fan on Sketchfab. The licence excludes Khronos logos and
  trademarks, so `tools/car_convert.py` replaces the logo textures (number plate, tyre sidewalls, emblem glow) with
  plain ones and a made-up number plate, and the steering-wheel badge is hidden in game.
- All shop names, brands, characters and story are original.
- Tim Tim: the original game's rigged cat (`assets/characters/timtim/tim_tim.glb`), built on J-Toastie's Cat from
  Poly Pizza, CC BY 3.0, as credited in `docs/ASSETS.md`. Decoded from meshopt with `tools/unmeshopt.py`.

## Controls

WASD move (camera-relative), Shift sprint, Space jump (handbrake in a car), F get in or out of the car,
T Lumo hacks (the nearest drone or patrol car within 40 m, otherwise a blackout of the street lights around you),
H horn, N skips an hour, M music on or off, mouse or right stick to look, Esc frees the mouse.

## Time and weather

The clock runs from a grey, drizzly sunrise (06:36): a full day takes 30 real minutes (`clock=48` game seconds
per real second; photo mode stops the clock). By day the sky is a smog haze, the shade a cool teal against warm
sun, most shops are open and the neon and holograms stay lit; at night three in four shutters come down and the
street lamps take over. In the browser build (WebGL 2: no bounce light) the ambient comes from the sky colours.

## Sound

Every sound is synthesised by `tools/make_audio.py` (numpy, then Ogg Vorbis), so there is nothing to license:
rain, the city by day (traffic, horns, crows) and by night (mains hum, crickets), thunder in heavy rain, the
Vahana's electric motor and tyres, police sirens and drone rotors (3D, pitched by speed), Lumo's hack, HUD cues,
and a 77-second loop in raga Bhairav over a tanpura drone with tabla. `scripts/audio/soundscape.gd` mixes
the ambience by time and rain; `motor_sound.gd` puts a loop on anything that moves.

## Police

`scripts/police/heat.gd` (autoload `Heat`) keeps the wanted stars. A sighting by any unit gives the first star;
crimes add more; each star cools off after 9 s + 4 s per star unseen. Units match the stars: searchlight drones
(`drone.gd`, two or more) that sweep around the last sighting and see you in their beam, and from two stars
patrol cars (`police_car.gd`) that spawn on real streets 90-170 m away and drive at you. In a blackout the
drones see half as far.

Photo-mode extras: `car_at=x,z,yaw` or `police_at=x,z,yaw` parks a car in shot, `heat=N` starts a search
(0) or N stars at the look point.

Then add OpenStreetMap streets, names and outlines from an `.osm` export (openstreetmap.org > Export):

```bash
.venv/bin/python osm_slice.py --slice ../../data/city/wright_town --osm central-jabalpur.osm
```

Street dressing is generated from these files at load (`scripts/world/street_kit.gd`): an electricity pole with
a lamp every ~34 m along each street and the wires between them, rolling shutters on closed shop bays, parked
cars under covers, and footpath clutter. The facade shader draws open shops and rooms with interior mapping, and
lays out its shop bays exactly where the kit puts shutters (same bay grid, same hash).

The slice is centred on Gol Bazar in Wright Town (the round market with radial streets), with Ranital pond to
the west and the flyover running north-south.
