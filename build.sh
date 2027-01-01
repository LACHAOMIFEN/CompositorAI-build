#!/bin/bash
set -euo pipefail
export PYTHONPATH="$PWD/overlay"
cp -R overlay/. source/
python3 -B overlay/test_assistant.py
python3 -m pip install --disable-pip-version-check 'pyinstaller>=6.14,<7' certifi pillow
if [[ -d /Applications/Xcode_26.6.app ]]; then export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer; fi
xcodebuild -version
test "$(uname -m)" = arm64
xcodebuild -quiet -project source/Compositor.xcodeproj -scheme Compositor -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$RUNNER_TEMP/Build" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ONLY_ACTIVE_ARCH=YES build
APP="$RUNNER_TEMP/Build/Build/Products/Release/Compositor.app"
test -x "$APP/Contents/MacOS/compositor-mcp"
python3 -m PyInstaller --noconfirm --windowed --onedir --name CompositorAI \
  --icon source/Compositor/Assets.xcassets/AppIcon.appiconset/app-icon-1024.png --paths overlay --collect-data certifi \
  --osx-bundle-identifier local.compositor.ai.launcher launcher.py
OUT=dist/CompositorAI.app
mkdir -p "$OUT/Contents/Helpers"
ditto "$APP" "$OUT/Contents/Helpers/Compositor.app"
/usr/libexec/PlistBuddy -c "Add :LSUIElement bool true" "$OUT/Contents/Info.plist"
codesign --force --sign - "$OUT"
codesign --verify --deep --strict --verbose "$OUT"
"$OUT/Contents/MacOS/CompositorAI" --self-test
mkdir stage
ditto "$OUT" stage/CompositorAI.app
cp overlay/LICENSE stage/LICENSE.txt
ln -s /Applications stage/Applications
hdiutil create -quiet -volname 'Compositor AI' -srcfolder stage -format UDZO CompositorAI-arm64.dmg
hdiutil verify CompositorAI-arm64.dmg
shasum -a 256 CompositorAI-arm64.dmg > SHA256.txt
cat SHA256.txt
