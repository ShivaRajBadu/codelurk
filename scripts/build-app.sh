#!/bin/sh
# Builds dist/CodeLurk.app for this Mac. With --release it is the one that people download: for Macs with Apple chips and
# with Intel ones, and it keeps itself up to date. What you build yourself doesn't, so your own changes are safe.
set -eu
cd "$(dirname "$0")/.."
version=$(head -n 1 VERSION)
updates=
if [ "${1:-}" = --release ]; then
  # Where it looks for new versions, and the public halves of the keys that may sign them.
  updates="<key>CodeLurkUpdates</key><dict><key>address</key><string>https://github.com/ShivaRajBadu/codelurk/releases/latest/download/update.txt</string>
<key>keys</key><array>$(sed -n 's/^\([^# ][^ ]*\).*/<string>\1<\/string>/p' Resources/update-keys.txt)</array></dict>"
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
cp Resources/AppIcon.icns Resources/mermaid.js.lzma Resources/Acknowledgements.txt LICENSE NOTICE "$app/Contents/Resources/"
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
<key>NSHumanReadableCopyright</key><string>$(sed -n 2p NOTICE). Apache License 2.0.</string>
$updates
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
