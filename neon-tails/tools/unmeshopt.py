"""Decode a .glb that uses EXT_meshopt_compression into a plain .glb Godot can import.

Usage: python unmeshopt.py in.glb out.glb   (needs the `meshoptimizer` and `numpy` Python packages)
"""
from __future__ import annotations

import json
import struct
import sys

import meshoptimizer as mo
import numpy as np


def read_glb(path: str) -> tuple[dict, bytes]:
    data = open(path, "rb").read()
    magic, _, length = struct.unpack("<4sII", data[:12])
    assert magic == b"glTF"
    off = 12
    js: dict = {}
    binchunk = b""
    while off < length:
        clen, ctype = struct.unpack("<II", data[off:off + 8])
        chunk = data[off + 8:off + 8 + clen]
        if ctype == 0x4E4F534A:
            js = json.loads(chunk)
        elif ctype == 0x004E4942:
            binchunk = chunk
        off += 8 + clen
    return js, binchunk


def write_glb(path: str, js: dict, binchunk: bytes) -> None:
    j = json.dumps(js, separators=(",", ":")).encode()
    j += b" " * ((4 - len(j) % 4) % 4)
    b = binchunk + b"\0" * ((4 - len(binchunk) % 4) % 4)
    total = 12 + 8 + len(j) + 8 + len(b)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<II", len(j), 0x4E4F534A) + j)
        f.write(struct.pack("<II", len(b), 0x004E4942) + b)


COMP = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NORM = {5120: 127.0, 5121: 255.0, 5122: 32767.0, 5123: 65535.0}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def _dequantize(js: dict, out: bytearray) -> None:
    """Rewrite quantized POSITION/NORMAL/TANGENT/TEXCOORD accessors (KHR_mesh_quantization) as float32."""
    targets: set[int] = set()
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            for name, idx in prim["attributes"].items():
                if name in ("POSITION", "NORMAL", "TANGENT") or name.startswith("TEXCOORD"):
                    targets.add(idx)
            for t in prim.get("targets", []):
                targets.update(t.values())
    for idx in sorted(targets):
        acc = js["accessors"][idx]
        if acc["componentType"] == 5126:
            continue
        view = js["bufferViews"][acc["bufferView"]]
        dt = np.dtype(COMP[acc["componentType"]])
        n = NCOMP[acc["type"]]
        stride = view.get("byteStride") or dt.itemsize * n
        base = view["byteOffset"] + acc.get("byteOffset", 0)
        arr = np.ndarray((acc["count"], n), dtype=dt, buffer=bytes(out), offset=base, strides=(stride, dt.itemsize)).astype(np.float32)
        if acc.get("normalized"):
            arr = np.maximum(arr / NORM[acc["componentType"]], -1.0)
        payload = arr.astype("<f4").tobytes()
        while len(out) % 4:
            out.append(0)
        js["bufferViews"].append({"buffer": 0, "byteOffset": len(out), "byteLength": len(payload)})
        out += payload
        acc["bufferView"] = len(js["bufferViews"]) - 1
        acc.pop("byteOffset", None)
        acc["componentType"] = 5126
        acc.pop("normalized", None)
        if "min" in acc:
            acc["min"] = arr.min(axis=0).tolist()
            acc["max"] = arr.max(axis=0).tolist()


def main(src: str, dst: str) -> None:
    js, binchunk = read_glb(src)
    out = bytearray()
    new_views = []
    for view in js["bufferViews"]:
        ext = view.get("extensions", {}).get("EXT_meshopt_compression")
        if ext:
            raw = binchunk[ext.get("byteOffset", 0):ext.get("byteOffset", 0) + ext["byteLength"]]
            count, stride, mode = ext["count"], ext["byteStride"], ext.get("mode", "ATTRIBUTES")
            if mode == "ATTRIBUTES":
                dec = mo.decode_vertex_buffer(count, stride, raw)
                filt = ext.get("filter", "NONE")
                if filt == "OCTAHEDRAL":
                    dec = mo.decode_filter_oct(dec, count, stride)
                elif filt == "QUATERNION":
                    dec = mo.decode_filter_quat(dec, count, stride)
                elif filt == "EXPONENTIAL":
                    dec = mo.decode_filter_exp(dec, count, stride)
            elif mode == "TRIANGLES":
                dec = mo.decode_index_buffer(count, stride, raw)
            else:
                dec = mo.decode_index_sequence(count, stride, raw)
            payload = np.asarray(dec).view(np.uint8).tobytes()[: count * stride]
            nv = {k: v for k, v in view.items() if k != "extensions"}
            nv["byteLength"] = len(payload)
            if mode == "ATTRIBUTES" and view.get("byteStride"):
                nv["byteStride"] = view["byteStride"]
        else:
            start = view.get("byteOffset", 0)
            payload = binchunk[start:start + view["byteLength"]]
            nv = dict(view)
        while len(out) % 4:
            out.append(0)
        nv["buffer"] = 0
        nv["byteOffset"] = len(out)
        out += payload
        new_views.append(nv)
    js["bufferViews"] = new_views
    _dequantize(js, out)
    js["buffers"] = [{"byteLength": len(out)}]
    for key in ("extensionsUsed", "extensionsRequired"):
        if key in js:
            js[key] = [e for e in js[key] if e not in ("EXT_meshopt_compression", "KHR_mesh_quantization")]
            if not js[key]:
                del js[key]
    write_glb(dst, js, bytes(out))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
