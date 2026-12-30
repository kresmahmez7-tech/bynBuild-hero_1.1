#!/usr/bin/env python3
"""Read-only report of a .glb (size, meshes, materials, skins, clips).
Usage: python3 tools/inspect_glb.py assets/user/soviet.glb
"""
import json, struct, sys


def main(path):
    with open(path, "rb") as f:
        magic, _version, _length = struct.unpack("<4sII", f.read(12))
        if magic != b"glTF":
            raise SystemExit("Not a binary glTF file")
        size, _kind = struct.unpack("<I4s", f.read(8))
        g = json.loads(f.read(size))
    acc = g.get("accessors", [])
    tris, lo, hi = 0, [1e9] * 3, [-1e9] * 3
    for m in g.get("meshes", []):
        for p in m["primitives"]:
            pos = acc[p["attributes"]["POSITION"]]
            n = acc[p["indices"]]["count"] if "indices" in p else pos["count"]
            tris += n // 3
            for i in range(3):
                lo[i] = min(lo[i], pos.get("min", [0, 0, 0])[i])
                hi[i] = max(hi[i], pos.get("max", [0, 0, 0])[i])
    print("meshes:", len(g.get("meshes", [])), " nodes:", len(g.get("nodes", [])), " triangles:", tris)
    print("local size (before node scale):", [round(hi[i] - lo[i], 3) for i in range(3)])
    print("materials:", [m.get("name") for m in g.get("materials", [])][:40])
    print("images:", len(g.get("images", [])), " skins:", len(g.get("skins", [])))
    print("animations:", [a.get("name") for a in g.get("animations", [])])
    print("node names:", [n.get("name") for n in g.get("nodes", [])][:80])
    if tris > 60000:
        print("WARNING: heavy for phones; consider decimating a copy.")


if __name__ == "__main__":
    main(sys.argv[1])
