#!/bin/sh
# Builds dist/CodeLurk.app for this Mac, or with --universal for Macs with Apple chips and with Intel ones.
set -eu
cd "$(dirname "$0")/.."
version=$(cat VERSION)
if [ "${1:-}" = --universal ]; then
  # One after the other: building for both at once needs the full Xcode.
  for chip in arm64 x86_64; do swift build -c release --product CodeLurk --triple "$chip-apple-macosx13.0" --scratch-path ".build/$chip"; done
  program=.build/CodeLurk-universal
  lipo -create .build/arm64/release/CodeLurk .build/x86_64/release/CodeLurk -output "$program"
else
  swift build -c release --product CodeLurk
  program=.build/release/CodeLurk
fi
app="dist/CodeLurk.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns Resources/mermaid.js.lzma Resources/Acknowledgements.txt "$app/Contents/Resources/"
cp scripts/lurk "$app/Contents/Resources/lurk"
cp "$program" "$app/Contents/MacOS/CodeLurk"
strip -x "$app/Contents/MacOS/CodeLurk"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CodeLurk</string>
<key>CFBundleIdentifier</key><string>io.github.shivarajbadu.codelurk</string>
<key>CFBundleExecutable</key><string>CodeLurk</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Folder or text file</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.folder</string><string>public.text</string><string>public.source-code</string></array>
</dict></array>
</dict></plist>
P
codesign --force --sign - "$app"
echo "Built $app"
