#!/usr/bin/env bash
set -euo pipefail

# Builds a 100% standalone, zero-dependency SkrepaTunnel.app (arm64)
# embedding sing-box, system scripts, default rules, and local .srs rule-sets.

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"
BUILD_OUT="$APP_DIR/build"
APP_BUNDLE="$BUILD_OUT/SkrepaTunnel.app"
VERSION="${VERSION:-1.0.0}"

SINGBOX_SRC="${SINGBOX_BIN:-/opt/homebrew/bin/sing-box}"
if [[ ! -x "$SINGBOX_SRC" ]]; then
  echo "ERROR: sing-box binary not found at $SINGBOX_SRC (install via: brew install sing-box)" >&2
  exit 1
fi

cd "$APP_DIR"

echo "=== 1. Preparing standalone bundle structure ==="
ICONSET_DIR="$BUILD_OUT/AppIcon.iconset"
rm -rf "$ICONSET_DIR" "$APP_BUNDLE"
mkdir -p \
  "$ICONSET_DIR" \
  "$APP_BUNDLE/Contents/MacOS" \
  "$APP_BUNDLE/Contents/Resources/bin" \
  "$APP_BUNDLE/Contents/Resources/scripts" \
  "$APP_BUNDLE/Contents/Resources/defaults" \
  "$APP_BUNDLE/Contents/Resources/rulesets"

echo "=== 2. Compiling SkrepaTunnel (Release arm64) ==="
SDK_PATH=$(xcrun --show-sdk-path)
xcrun swiftc \
  -O \
  -target arm64-apple-macosx14.0 \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -framework SwiftUI \
  -framework AppKit \
  -framework Foundation \
  -framework Security \
  "$APP_DIR"/Sources/SkrepaTunnel/*.swift \
  -o "$APP_BUNDLE/Contents/MacOS/SkrepaTunnel"
chmod 755 "$APP_BUNDLE/Contents/MacOS/SkrepaTunnel"

echo "=== 3. Embedding sing-box, scripts, default rules, and .srs databases ==="
cp -L "$SINGBOX_SRC" "$APP_BUNDLE/Contents/Resources/bin/sing-box"
chmod 755 "$APP_BUNDLE/Contents/Resources/bin/sing-box"

for script in skrepa-ctl install-system.sh uninstall-system.sh update-rulesets.sh test-transports.sh; do
  cp "$PROJECT_ROOT/client-mac/$script" "$APP_BUNDLE/Contents/Resources/scripts/$script"
  chmod 755 "$APP_BUNDLE/Contents/Resources/scripts/$script"
done

cp "$PROJECT_ROOT/client-mac/vpn-rules.json" "$APP_BUNDLE/Contents/Resources/defaults/vpn-rules.json"

if [[ -d "$PROJECT_ROOT/client-mac/rulesets" ]]; then
  cp "$PROJECT_ROOT/client-mac/rulesets"/*.srs "$APP_BUNDLE/Contents/Resources/rulesets/" 2>/dev/null || true
fi
SRS_COUNT=$(ls -1 "$APP_BUNDLE/Contents/Resources/rulesets"/*.srs 2>/dev/null | wc -l | tr -d ' ')
echo "Embedded sing-box + ${SRS_COUNT} local .srs rule-sets"

echo "=== 4. Generating AppIcon.icns ==="
swift - "$BUILD_OUT/icon_1024.png" <<'SWIFT'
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
SWIFT

for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$BUILD_OUT/icon_1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z $sz2 $sz2 "$BUILD_OUT/icon_1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
python3 - "$ICONSET_DIR" "$APP_BUNDLE/Contents/Resources/AppIcon.icns" <<'PY'
import os, struct, sys
iconset, out_icns = sys.argv[1], sys.argv[2]
mapping = [
    (b"icp4", "icon_16x16.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic11", "icon_16x16@2x.png"),
    (b"ic12", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic13", "icon_128x128@2x.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic14", "icon_256x256@2x.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = []
for tag, fname in mapping:
    data = open(os.path.join(iconset, fname), "rb").read()
    chunks.append(struct.pack(">4sI", tag, len(data) + 8) + data)
body = b"".join(chunks)
with open(out_icns, "wb") as f:
    f.write(struct.pack(">4sI", b"icns", len(body) + 8) + body)
PY
rm -rf "$ICONSET_DIR" "$BUILD_OUT/icon_1024.png"

echo "=== 5. Writing Info.plist & signing SkrepaTunnel.app ==="
cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>ru</string>
  <key>CFBundleExecutable</key>
  <string>SkrepaTunnel</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>local.skrepatunnel.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>SkrepaTunnel</string>
  <key>CFBundleDisplayName</key>
  <string>SkrepaTunnel</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

# Sign embedded binary first, then the entire app bundle
SIGN_ID="${CODESIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_ID" "$APP_BUNDLE/Contents/Resources/bin/sing-box"
codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"

echo "OK: Built standalone ${APP_BUNDLE}"
