#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_NAME="EKOLOCO"
VERSION="${1:-0.1.1}"
BUNDLE_ID="com.ekoloco.player"
APP_DIR="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}-${VERSION}.dmg"
STAGING_DIR="${DIST_DIR}/dmg-staging"
ICONSET_DIR="${DIST_DIR}/AppIcon.iconset"

cd "${ROOT_DIR}"

if [ ! -f "${ROOT_DIR}/eko-ffi/lib/libeko_ffi.a" ]; then
    echo "→ libeko_ffi.a not found, building Rust FFI library..."
    bash "${SCRIPT_DIR}/build-eko-ffi.sh"
fi

echo "→ Building ${APP_NAME} (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [ ! -f "${BIN_PATH}" ]; then
    echo "ERROR: Release binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "→ Generating monochrome Apple-style app icon..."
rm -rf "${DIST_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources" "${ICONSET_DIR}"

# Render a crisp 1024x1024 icon matching EKOLOCOMark using AppKit
cat > "${DIST_DIR}/gen_icon.swift" <<'SWIFT'
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

let rect = NSRect(x: 0, y: 0, width: size, height: size)
let inset: CGFloat = size * 0.08
let bodyRect = rect.insetBy(dx: inset, dy: inset)
let radius: CGFloat = bodyRect.width * 0.225
let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: radius, yRadius: radius)

let bgGradient = NSGradient(colors: [
    NSColor(calibratedWhite: 0.985, alpha: 1.0),
    NSColor(calibratedWhite: 0.895, alpha: 1.0)
])!
bgGradient.draw(in: bodyPath, angle: -90)

NSColor(calibratedWhite: 0.78, alpha: 0.85).setStroke()
bodyPath.lineWidth = size * 0.008
bodyPath.stroke()

let ink = NSColor(calibratedWhite: 0.14, alpha: 1.0)
ink.setStroke()
ink.setFill()

let center = NSPoint(x: size / 2, y: size / 2)
let ringRadii: [CGFloat] = [size * 0.315, size * 0.24, size * 0.165]
let ringWidth: CGFloat = size * 0.026
for r in ringRadii {
    let ring = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    ring.lineWidth = ringWidth
    ring.stroke()
}

// 7 centered rounded waveform bars
let barHeights: [CGFloat] = [0.065, 0.135, 0.195, 0.245, 0.185, 0.125, 0.065]
let barWidth: CGFloat = size * 0.024
let spacing: CGFloat = size * 0.036
let totalW = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * (spacing - barWidth)
let startX = center.x - totalW / 2
for (i, hFrac) in barHeights.enumerated() {
    let h = size * hFrac
    let x = startX + CGFloat(i) * spacing
    let y = center.y - h / 2
    let bar = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: barWidth, height: h), xRadius: barWidth / 2, yRadius: barWidth / 2)
    bar.fill()
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to render icon PNG\n", stderr)
    exit(1)
}
let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
try png.write(to: outURL)
SWIFT

MASTER_PNG="${DIST_DIR}/icon_1024.png"
swift "${DIST_DIR}/gen_icon.swift" "${MASTER_PNG}"
rm -f "${DIST_DIR}/gen_icon.swift"

for s in 16 32 128 256 512; do
    sips -z "$s" "$s" "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z "$d" "$d" "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "${ICONSET_DIR}" -o "${APP_DIR}/Contents/Resources/AppIcon.icns"
rm -rf "${ICONSET_DIR}" "${MASTER_PNG}"

echo "→ Assembling ${APP_DIR}..."
cp "${BIN_PATH}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_DIR}/Contents/MacOS/${APP_NAME}"

cat > "${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.music</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
PLIST

echo "→ Ad-hoc signing ${APP_DIR}..."
codesign --force --deep --sign - "${APP_DIR}"

echo "→ Creating DMG at ${DMG_PATH}..."
rm -rf "${STAGING_DIR}" "${DMG_PATH}"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_DIR}" "${STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGING_DIR}/Applications"

hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov -format UDZO \
    "${DMG_PATH}"

rm -rf "${STAGING_DIR}"

echo ""
echo "✓ Built app bundle: ${APP_DIR}"
echo "✓ Built DMG image:  ${DMG_PATH}"
