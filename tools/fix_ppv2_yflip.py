#!/usr/bin/env python3
"""
Fix Unity PostProcessing Stack v2 (Hidden/PostProcessing/*) shaders translated
from Direct3D 11 bytecode to OpenGL ES 3.00 by pmhlslcc.

On Direct3D 11, StdLib.hlsl compiles `#if UNITY_UV_STARTS_AT_TOP` branches that
vertically flip fullscreen-triangle UVs (y = 1 - y) to cancel D3D11's inverted
render-target Y axis. On OpenGL ES 3.00 (UNITY_UV_STARTS_AT_TOP == 0), those
baked flips invert the rendered scene upside-down while UI/subtitles stay upright.

Each replacement preserves the EXACT byte length of the GLSL source string so
all Unity ShaderSubProgram offsets, string lengths, and 4-byte alignments stay
100% unchanged.
"""
import sys
import lz4.block
import UnityPy

REPLACEMENTS = [
    (
        b"u_xlat0.xy * vec2(0.5, -0.5) + vec2(0.0, 1.0);",
        b"u_xlat0.xy * vec2(0.5,  0.5) + vec2(0.0, 0.0);",
    ),
    (
        b"in_POSITION0.xy * vec2(0.5, -0.5) + vec2(0.5, 0.5);",
        b"in_POSITION0.xy * vec2(0.5,  0.5) + vec2(0.5, 0.5);",
    ),
    (
        b"in_TEXCOORD0.xy * vec2(1.0, -1.0) + vec2(0.0, 1.0);",
        b"in_TEXCOORD0.xy * vec2(1.0,  1.0) + vec2(0.0, 0.0);",
    ),
    (
        b"u_xlat0 * vec4(0.5, -0.5, 0.5, -0.5) + vec4(0.0, 1.0, 0.0, 1.0);",
        b"u_xlat0 * vec4(0.5,  0.5, 0.5,  0.5) + vec4(0.0, 0.0, 0.0, 0.0);",
    ),
]

for old, new in REPLACEMENTS:
    assert len(old) == len(new), f"Length mismatch: {len(old)} != {len(new)}"


def fix_assets(path: str) -> None:
    env = UnityPy.load(path)
    shaders_fixed = 0
    total_subs = 0

    for o in env.objects:
        if o.type.name != "Shader":
            continue
        t = o.read_typetree()
        nm = t.get("m_ParsedForm", {}).get("m_Name", "")
        if not nm.startswith("Hidden/PostProcessing/"):
            continue
        plats = t.get("platforms", [])
        if 9 not in plats:
            continue

        blob = bytes(t["compressedBlob"])
        offsets = list(t["offsets"])
        clens = list(t["compressedLengths"])
        ulens = list(t["decompressedLengths"])

        # Rebuild compressedBlob per platform (each entry may be int or list[int])
        new_blob = bytearray()
        new_offsets = []
        new_clens = []
        changed_shader = False

        for pi, plat in enumerate(plats):
            off_entry = offsets[pi]
            cl_entry = clens[pi]
            ul_entry = ulens[pi]
            is_list = isinstance(off_entry, list)
            offs_l = off_entry if is_list else [off_entry]
            cls_l = cl_entry if is_list else [cl_entry]
            uls_l = ul_entry if is_list else [ul_entry]

            out_offs, out_cls = [], []
            for off, cl, ul in zip(offs_l, cls_l, uls_l):
                chunk = blob[off:off + cl]
                if plat == 9:
                    raw = lz4.block.decompress(chunk, uncompressed_size=ul)
                    patched = raw
                    for old, new in REPLACEMENTS:
                        cnt = patched.count(old)
                        if cnt:
                            patched = patched.replace(old, new)
                            total_subs += cnt
                            changed_shader = True
                    if patched != raw:
                        assert len(patched) == len(raw) == ul
                        chunk = lz4.block.compress(patched, store_size=False)
                out_offs.append(len(new_blob))
                out_cls.append(len(chunk))
                new_blob.extend(chunk)

            new_offsets.append(out_offs if is_list else out_offs[0])
            new_clens.append(out_cls if is_list else out_cls[0])

        if changed_shader:
            t["compressedBlob"] = bytes(new_blob)
            t["offsets"] = new_offsets
            t["compressedLengths"] = new_clens
            o.save_typetree(t)
            shaders_fixed += 1
            print(f"  [fix_ppv2] Fixed {nm}")

    if shaders_fixed:
        out_bytes = env.file.save()
        tmp = path + ".tmp"
        with open(tmp, "wb") as f:
            f.write(out_bytes)
        import os
        os.replace(tmp, path)
    print(f"[fix_ppv2] Done: patched {shaders_fixed} shaders ({total_subs} vertex UV flips removed) in {path}")


if __name__ == "__main__":
    fix_assets(sys.argv[1])
