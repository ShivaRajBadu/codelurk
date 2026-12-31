#!/bin/sh
# Builds dist/CodeLurk.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product CodeLurk
app="dist/CodeLurk.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns Resources/mermaid.js.lzma Resources/Acknowledgements.txt "$app/Contents/Resources/"
cp scripts/lurk "$app/Contents/Resources/lurk"
cp .build/release/CodeLurk "$app/Contents/MacOS/CodeLurk"
strip -x "$app/Contents/MacOS/CodeLurk"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CodeLurk</string>
<key>CFBundleIdentifier</key><string>local.codelurk</string>
<key>CFBundleExecutable</key><string>CodeLurk</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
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
