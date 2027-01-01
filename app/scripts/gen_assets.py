#!/usr/bin/env python3
"""
Cross-platform asset generator for SkrepaTunnel (pure Python stdlib — works on Linux & macOS).

Modes:
  gen_assets.py windows <icons_dir> <out.ico> <out_windows_amd64.syso> [version]
  gen_assets.py macos   <icons_dir> <out.icns>
"""

import os
import re
import struct
import sys


def make_manifest_xml(version: str) -> bytes:
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)", version.strip())
    win_ver = f"{m.group(1)}.{m.group(2)}.{m.group(3)}.0" if m else "1.0.0.0"
    xml = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity version="{win_ver}" processorArchitecture="amd64" name="SkrepaTunnel" type="win32"/>
  <description>SkrepaTunnel — Personal Cascade VPN</description>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="asInvoker" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
  <dependency>
    <dependentAssembly>
      <assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls" version="6.0.0.0"
        processorArchitecture="amd64" publicKeyToken="6595b64144ccf1df" language="*"/>
    </dependentAssembly>
  </dependency>
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2, PerMonitor</dpiAwareness>
    </windowsSettings>
  </application>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}}"/>
      <supportedOS Id="{{1f676c76-80e1-4239-95bb-83d0f6d0da78}}"/>
    </application>
  </compatibility>
</assembly>
"""
    return xml.encode("utf-8")


def load_png(icons_dir: str, sz: int) -> bytes:
    path = os.path.join(icons_dir, f"icon_{sz}.png")
    with open(path, "rb") as f:
        return f.read()


def build_ico(images):
    header = struct.pack("<HHH", 0, 1, len(images))
    entries = []
    offset = 6 + 16 * len(images)
    for sz, png_data in images:
        dim = 0 if sz >= 256 else sz
        entries.append(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(png_data), offset))
        offset += len(png_data)
    return header + b"".join(entries) + b"".join(d for _, d in images)


def build_group_icon_data(images):
    out = bytearray(struct.pack("<HHH", 0, 1, len(images)))
    for idx, (sz, png_data) in enumerate(images, start=1):
        dim = 0 if sz >= 256 else sz
        out += struct.pack("<BBBBHHIH", dim, dim, 0, 0, 1, 32, len(png_data), idx)
    return bytes(out)


def align4(n: int) -> int:
    return (n + 3) & ~3


def build_rsrc_coff_amd64(resources):
    tree = {}
    for tid, nid, lid, data in resources:
        tree.setdefault(tid, {}).setdefault(nid, {})[lid] = data

    sorted_types = sorted(tree.keys())
    l1_size = 16 + 8 * len(sorted_types)

    l2_offsets = {}
    cursor = l1_size
    for tid in sorted_types:
        l2_offsets[tid] = cursor
        cursor += 16 + 8 * len(tree[tid])

    l3_offsets = {}
    for tid in sorted_types:
        for nid in sorted(tree[tid].keys()):
            l3_offsets[(tid, nid)] = cursor
            cursor += 16 + 8 * len(tree[tid][nid])

    data_entry_offsets = {}
    ordered_leaves = []
    for tid in sorted_types:
        for nid in sorted(tree[tid].keys()):
            for lid in sorted(tree[tid][nid].keys()):
                data_entry_offsets[(tid, nid, lid)] = cursor
                ordered_leaves.append((tid, nid, lid, tree[tid][nid][lid]))
                cursor += 16

    cursor = align4(cursor)
    payload_offsets = {}
    for tid, nid, lid, data in ordered_leaves:
        payload_offsets[(tid, nid, lid)] = cursor
        cursor = align4(cursor + len(data))

    rsrc = bytearray(cursor)

    def write_dir(off, entries):
        struct.pack_into("<IIHHHH", rsrc, off, 0, 0, 0, 0, 0, len(entries))
        p = off + 16
        for entry_id, target in entries:
            struct.pack_into("<II", rsrc, p, entry_id, target)
            p += 8

    write_dir(0, [(tid, 0x80000000 | l2_offsets[tid]) for tid in sorted_types])
    for tid in sorted_types:
        nids = sorted(tree[tid].keys())
        write_dir(l2_offsets[tid], [(nid, 0x80000000 | l3_offsets[(tid, nid)]) for nid in nids])
    for tid in sorted_types:
        for nid in sorted(tree[tid].keys()):
            lids = sorted(tree[tid][nid].keys())
            write_dir(l3_offsets[(tid, nid)], [(lid, data_entry_offsets[(tid, nid, lid)]) for lid in lids])

    relocs = bytearray()
    for tid, nid, lid, data in ordered_leaves:
        de_off = data_entry_offsets[(tid, nid, lid)]
        p_off = payload_offsets[(tid, nid, lid)]
        struct.pack_into("<IIII", rsrc, de_off, p_off, len(data), 0, 0)
        rsrc[p_off:p_off + len(data)] = data
        relocs += struct.pack("<IIH", de_off, 0, 3)

    num_relocs = len(ordered_leaves)
    coff_header_size = 20
    sec_header_size = 40
    raw_data_ptr = coff_header_size + sec_header_size
    reloc_ptr = raw_data_ptr + len(rsrc)
    sym_ptr = reloc_ptr + len(relocs)

    coff_hdr = struct.pack("<HHIIIHH", 0x8664, 1, 0, sym_ptr, 1, 0, 0)
    sec_hdr = struct.pack(
        "<8sIIIIIIHHI",
        b".rsrc\x00\x00\x00", 0, 0, len(rsrc), raw_data_ptr,
        reloc_ptr, 0, num_relocs, 0, 0x40000040,
    )
    sym_entry = struct.pack("<8sIhHBB", b".rsrc\x00\x00\x00", 0, 1, 0, 3, 0)
    str_table = struct.pack("<I", 4)
    return coff_hdr + sec_hdr + bytes(rsrc) + bytes(relocs) + sym_entry + str_table


def generate_windows(icons_dir: str, out_ico: str, out_syso: str, version: str):
    sizes = (16, 32, 48, 256)
    images = [(sz, load_png(icons_dir, sz)) for sz in sizes]

    ico_bytes = build_ico(images)
    with open(out_ico, "wb") as f:
        f.write(ico_bytes)

    resources = []
    for idx, (_, png_data) in enumerate(images, start=1):
        resources.append((3, idx, 0x0409, png_data))
    resources.append((14, 1, 0x0409, build_group_icon_data(images)))
    resources.append((24, 1, 0x0409, make_manifest_xml(version)))

    syso_bytes = build_rsrc_coff_amd64(resources)
    with open(out_syso, "wb") as f:
        f.write(syso_bytes)

    print(f"OK: generated {out_ico} ({len(ico_bytes)} B) and {out_syso} ({len(syso_bytes)} B)")


def generate_macos(icons_dir: str, out_icns: str):
    mapping = [
        (b"icp4", 16),
        (b"icp5", 32),
        (b"ic11", 32),
        (b"ic12", 64),
        (b"ic07", 128),
        (b"ic13", 256),
        (b"ic08", 256),
        (b"ic14", 512),
        (b"ic09", 512),
        (b"ic10", 1024),
    ]
    chunks = []
    for tag, sz in mapping:
        data = load_png(icons_dir, sz)
        chunks.append(struct.pack(">4sI", tag, len(data) + 8) + data)
    body = b"".join(chunks)
    icns_bytes = struct.pack(">4sI", b"icns", len(body) + 8) + body
    with open(out_icns, "wb") as f:
        f.write(icns_bytes)
    print(f"OK: generated {out_icns} ({len(icns_bytes)} B)")


def main():
    if len(sys.argv) >= 5 and sys.argv[1] == "windows":
        ver = sys.argv[5] if len(sys.argv) >= 6 else "1.0.0"
        generate_windows(sys.argv[2], sys.argv[3], sys.argv[4], ver)
    elif len(sys.argv) == 4 and sys.argv[1] == "macos":
        generate_macos(sys.argv[2], sys.argv[3])
    else:
        print(
            "Usage:\n"
            f"  {sys.argv[0]} windows <icons_dir> <out.ico> <out.syso> [version]\n"
            f"  {sys.argv[0]} macos   <icons_dir> <out.icns>",
            file=sys.stderr,
        )
        sys.exit(1)


if __name__ == "__main__":
    main()
