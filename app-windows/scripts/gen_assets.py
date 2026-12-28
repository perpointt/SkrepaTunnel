#!/usr/bin/env python3
"""
Generates SkrepaTunnel Windows AppIcon.ico (16/32/48/256px) and a valid x64 COFF
resource object (resource_windows_amd64.syso) containing RT_ICON, RT_GROUP_ICON (id=1),
and a PerMonitorV2 DPI-aware RT_MANIFEST (id=1).

Zero external dependencies beyond macOS swift + sips (or pre-rendered PNGs).
"""

import os
import struct
import subprocess
import sys
import tempfile

MANIFEST_XML = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity version="1.0.0.0" processorArchitecture="amd64" name="SkrepaTunnel" type="win32"/>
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
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/>
      <supportedOS Id="{1f676c76-80e1-4239-95bb-83d0f6d0da78}"/>
    </application>
  </compatibility>
</assembly>
""".encode("utf-8")

SWIFT_ICON_RENDERER = r"""
import AppKit
import CoreGraphics

let outPath = CommandLine.arguments[1]
let size: CGFloat = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: Int(size),
    height: Int(size),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { exit(1) }

let rect = CGRect(x: 64, y: 64, width: size - 128, height: size - 128)
let bgPath = CGPath(roundedRect: rect, cornerWidth: 200, cornerHeight: 200, transform: nil)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

let colors = [
    CGColor(red: 0.06, green: 0.11, blue: 0.22, alpha: 1.0),
    CGColor(red: 0.07, green: 0.23, blue: 0.36, alpha: 1.0),
    CGColor(red: 0.04, green: 0.38, blue: 0.48, alpha: 1.0),
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
}
ctx.restoreGState()

ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(red: 0.35, green: 0.85, blue: 0.98, alpha: 0.35))
ctx.setLineWidth(14)
ctx.strokePath()

let shield = CGMutablePath()
shield.move(to: CGPoint(x: 512, y: 815))
shield.addLine(to: CGPoint(x: 755, y: 720))
shield.addLine(to: CGPoint(x: 745, y: 470))
shield.addCurve(to: CGPoint(x: 512, y: 205), control1: CGPoint(x: 735, y: 330), control2: CGPoint(x: 625, y: 245))
shield.addCurve(to: CGPoint(x: 279, y: 470), control1: CGPoint(x: 399, y: 245), control2: CGPoint(x: 289, y: 330))
shield.addLine(to: CGPoint(x: 269, y: 720))
shield.closeSubpath()

ctx.saveGState()
ctx.addPath(shield)
ctx.setFillColor(CGColor(red: 0.08, green: 0.16, blue: 0.28, alpha: 0.88))
ctx.fillPath()
ctx.addPath(shield)
ctx.setStrokeColor(CGColor(red: 0.24, green: 0.86, blue: 0.95, alpha: 0.95))
ctx.setLineWidth(26)
ctx.setLineJoin(.round)
ctx.strokePath()
ctx.restoreGState()

ctx.saveGState()
ctx.translateBy(x: 512, y: 520)
ctx.rotate(by: -0.45)
let clip = CGMutablePath()
clip.move(to: CGPoint(x: -55, y: -115))
clip.addLine(to: CGPoint(x: -55, y: 95))
clip.addArc(center: CGPoint(x: 0, y: 95), radius: 55, startAngle: .pi, endAngle: 0, clockwise: true)
clip.addLine(to: CGPoint(x: 55, y: -105))
clip.addArc(center: CGPoint(x: 10, y: -105), radius: 45, startAngle: 0, endAngle: .pi, clockwise: true)
clip.addLine(to: CGPoint(x: -35, y: 65))
clip.addArc(center: CGPoint(x: -5, y: 65), radius: 30, startAngle: .pi, endAngle: 0, clockwise: true)
clip.addLine(to: CGPoint(x: 25, y: -60))

ctx.addPath(clip)
ctx.setStrokeColor(CGColor(red: 0.94, green: 0.99, blue: 1.0, alpha: 1.0))
ctx.setLineWidth(30)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.strokePath()
ctx.restoreGState()

guard let cgImage = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outPath))
"""


def render_icon_pngs(sizes=(16, 32, 48, 256)):
    with tempfile.TemporaryDirectory(dir="/tmp") as tmp:
        master = os.path.join(tmp, "icon_1024.png")
        modcache = os.path.join(tmp, "modcache")
        os.makedirs(modcache, exist_ok=True)
        env = os.environ.copy()
        env["CLANG_MODULE_CACHE_PATH"] = modcache
        subprocess.run(
            ["swift", "-module-cache-path", modcache, "-", master],
            input=SWIFT_ICON_RENDERER.encode("utf-8"),
            env=env,
            check=True,
        )
        images = []
        for sz in sizes:
            out = os.path.join(tmp, f"icon_{sz}.png")
            subprocess.run(["sips", "-z", str(sz), str(sz), master, "--out", out],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            with open(out, "rb") as f:
                images.append((sz, f.read()))
        return images


def build_ico(images):
    # Standard PNG-compressed ICO (supported since Windows Vista)
    header = struct.pack("<HHH", 0, 1, len(images))
    entries = []
    offset = 6 + 16 * len(images)
    for sz, png_data in images:
        dim = 0 if sz >= 256 else sz
        entries.append(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(png_data), offset))
        offset += len(png_data)
    return header + b"".join(entries) + b"".join(d for _, d in images)


def build_group_icon_data(images):
    # GRPICONDIR + GRPICONDIRENTRY[] referencing RT_ICON IDs 1..N
    out = bytearray(struct.pack("<HHH", 0, 1, len(images)))
    for idx, (sz, png_data) in enumerate(images, start=1):
        dim = 0 if sz >= 256 else sz
        out += struct.pack("<BBBBHHIH", dim, dim, 0, 0, 1, 32, len(png_data), idx)
    return bytes(out)


def align4(n):
    return (n + 3) & ~3


def build_rsrc_coff_amd64(resources):
    """
    resources: list of (type_id: int, name_id: int, lang_id: int, data: bytes)
    Builds a Windows x64 COFF object file with a single .rsrc section.
    """
    # Organize into 3-level tree: type_id -> name_id -> lang_id -> data
    tree = {}
    for tid, nid, lid, data in resources:
        tree.setdefault(tid, {}).setdefault(nid, {})[lid] = data

    sorted_types = sorted(tree.keys())

    # Calculate directory sizes first
    # Level 1 (root): 16 + 8 * len(types)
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

    # Data entries (16 bytes each)
    data_entry_offsets = {}
    ordered_leaves = []
    for tid in sorted_types:
        for nid in sorted(tree[tid].keys()):
            for lid in sorted(tree[tid][nid].keys()):
                data_entry_offsets[(tid, nid, lid)] = cursor
                ordered_leaves.append((tid, nid, lid, tree[tid][nid][lid]))
                cursor += 16

    cursor = align4(cursor)

    # Raw payload offsets
    payload_offsets = {}
    for tid, nid, lid, data in ordered_leaves:
        payload_offsets[(tid, nid, lid)] = cursor
        cursor = align4(cursor + len(data))

    rsrc = bytearray(cursor)

    def write_dir(off, entries):
        # IMAGE_RESOURCE_DIRECTORY: Characteristics, TimeDateStamp, Major, Minor, NumberOfNamedEntries, NumberOfIdEntries
        struct.pack_into("<IIHHHH", rsrc, off, 0, 0, 0, 0, 0, len(entries))
        p = off + 16
        for entry_id, target in entries:
            struct.pack_into("<II", rsrc, p, entry_id, target)
            p += 8

    # Write Level 1
    write_dir(0, [(tid, 0x80000000 | l2_offsets[tid]) for tid in sorted_types])

    # Write Level 2
    for tid in sorted_types:
        nids = sorted(tree[tid].keys())
        write_dir(l2_offsets[tid], [(nid, 0x80000000 | l3_offsets[(tid, nid)]) for nid in nids])

    # Write Level 3
    for tid in sorted_types:
        for nid in sorted(tree[tid].keys()):
            lids = sorted(tree[tid][nid].keys())
            write_dir(l3_offsets[(tid, nid)], [(lid, data_entry_offsets[(tid, nid, lid)]) for lid in lids])

    # Write IMAGE_RESOURCE_DATA_ENTRY + payloads + relocations
    relocs = bytearray()
    for tid, nid, lid, data in ordered_leaves:
        de_off = data_entry_offsets[(tid, nid, lid)]
        p_off = payload_offsets[(tid, nid, lid)]
        # OffsetToData (RVA relocated via IMAGE_REL_AMD64_ADDR32NB), Size, CodePage, Reserved
        struct.pack_into("<IIII", rsrc, de_off, p_off, len(data), 0, 0)
        rsrc[p_off:p_off + len(data)] = data
        # COFF Relocation (10 bytes): VirtualAddress, SymbolTableIndex, Type (3 = IMAGE_REL_AMD64_ADDR32NB)
        relocs += struct.pack("<IIH", de_off, 0, 3)

    num_relocs = len(ordered_leaves)
    coff_header_size = 20
    sec_header_size = 40
    raw_data_ptr = coff_header_size + sec_header_size
    reloc_ptr = raw_data_ptr + len(rsrc)
    sym_ptr = reloc_ptr + len(relocs)

    # COFF File Header (AMD64 = 0x8664)
    coff_hdr = struct.pack(
        "<HHIIIHH",
        0x8664,      # Machine
        1,           # NumberOfSections
        0,           # TimeDateStamp
        sym_ptr,     # PointerToSymbolTable
        1,           # NumberOfSymbols
        0,           # SizeOfOptionalHeader
        0,           # Characteristics
    )

    # Section Header (.rsrc)
    sec_hdr = struct.pack(
        "<8sIIIIIIHHI",
        b".rsrc\x00\x00\x00",
        0,                  # VirtualSize
        0,                  # VirtualAddress
        len(rsrc),          # SizeOfRawData
        raw_data_ptr,       # PointerToRawData
        reloc_ptr,          # PointerToRelocations
        0,                  # PointerToLinenumbers
        num_relocs,         # NumberOfRelocations
        0,                  # NumberOfLinenumbers
        0x40000040,         # IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ
    )

    # Symbol Table Entry (18 bytes): .rsrc section symbol
    sym_entry = struct.pack(
        "<8sIhHBB",
        b".rsrc\x00\x00\x00",
        0,  # Value
        1,  # SectionNumber (1-based)
        0,  # Type
        3,  # IMAGE_SYM_CLASS_STATIC
        0,  # NumberOfAuxSymbols
    )

    # Empty string table (4-byte length = 4)
    str_table = struct.pack("<I", 4)

    return coff_hdr + sec_hdr + bytes(rsrc) + bytes(relocs) + sym_entry + str_table


def main():
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <out.ico> <out_windows_amd64.syso>", file=sys.stderr)
        sys.exit(1)

    out_ico, out_syso = sys.argv[1], sys.argv[2]
    images = render_icon_pngs((16, 32, 48, 256))

    ico_bytes = build_ico(images)
    with open(out_ico, "wb") as f:
        f.write(ico_bytes)

    resources = []
    # RT_ICON = 3, IDs 1..N
    for idx, (_, png_data) in enumerate(images, start=1):
        resources.append((3, idx, 0x0409, png_data))
    # RT_GROUP_ICON = 14, ID = 1
    resources.append((14, 1, 0x0409, build_group_icon_data(images)))
    # RT_MANIFEST = 24, ID = 1
    resources.append((24, 1, 0x0409, MANIFEST_XML))

    syso_bytes = build_rsrc_coff_amd64(resources)
    with open(out_syso, "wb") as f:
        f.write(syso_bytes)

    print(f"OK: generated {out_ico} ({len(ico_bytes)} B) and {out_syso} ({len(syso_bytes)} B)")


if __name__ == "__main__":
    main()
