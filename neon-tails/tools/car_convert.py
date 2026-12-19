# Converts the Khronos "Car Concept" glb into assets/vehicles/concept_car/ with its logo textures replaced.
# Usage: python car_convert.py CarConcept.glb ../assets/vehicles/concept_car
import json, struct, sys, os
import numpy as np
from PIL import Image, ImageDraw, ImageFont
src, out_dir = sys.argv[1], sys.argv[2]
b = open(src, 'rb').read()
l = struct.unpack('<I', b[12:16])[0]
j = json.loads(b[20:20 + l])
bin0 = 20 + l
bl = struct.unpack('<I', b[bin0:bin0 + 4])[0]
data = b[bin0 + 8:bin0 + 8 + bl]
os.makedirs(out_dir, exist_ok=True)
open(os.path.join(out_dir, 'concept_car.bin'), 'wb').write(data)
j['buffers'] = [{'byteLength': len(data), 'uri': 'concept_car.bin'}]
for i, im in enumerate(j['images']):
    bv = j['bufferViews'][im['bufferView']]
    raw = data[bv.get('byteOffset', 0):bv.get('byteOffset', 0) + bv['byteLength']]
    name = f'tex_{i}.png'
    p = os.path.join(out_dir, name)
    open(p, 'wb').write(raw)
    img = Image.open(p)
    # Remove third-party logos (the licence excludes trademarks).
    if i == 3:   # logo sheet sampled as an emissive glow: make it dark
        Image.new('RGB', img.size, (0, 0, 0)).save(p)
    if i == 10:  # tyre sidewall albedo with a printed logo: plain rubber
        Image.new('RGB', img.size, (29, 29, 29)).save(p)
    if i == 11:  # tyre sidewall normal map with embossed lettering: flat
        Image.new('RGB', img.size, (128, 128, 255)).save(p)
    j['images'][i] = {'uri': name, 'mimeType': 'image/png'}
# A new number plate for the License material: white, black characters, an invented registration.
plate = Image.new('RGB', (512, 128), (236, 236, 230))
d = ImageDraw.Draw(plate)
d.rectangle([3, 3, 508, 124], outline=(20, 20, 20), width=5)
try:
    f = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 74)
except OSError:
    f = ImageFont.load_default()
d.text((256, 66), 'NT 89 TT 2089', fill=(15, 15, 15), font=f, anchor='mm')
plate.save(os.path.join(out_dir, 'plate.png'))
j['images'].append({'uri': 'plate.png', 'mimeType': 'image/png'})
j['textures'].append({'source': len(j['images']) - 1, 'sampler': 0})
for m in j['materials']:
    if m.get('name') == 'License':
        m['pbrMetallicRoughness']['baseColorTexture'] = {'index': len(j['textures']) - 1}
json.dump(j, open(os.path.join(out_dir, 'concept_car.gltf'), 'w'))
print('ok', len(j['images']), 'images')
