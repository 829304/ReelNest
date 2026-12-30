#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sdk="${FLUTTER_ROOT:-$PWD/../../.fvm/macos}/bin"
: "${PROBE_DIR:?Set PROBE_DIR to a dedicated empty temporary directory}"
mkdir -p "$PROBE_DIR"
dest="$(cd "$PROBE_DIR" && pwd -P)"
if [[ ! -f "$dest/.render-probe" ]]; then
  [[ -z "$(ls -A "$dest")" ]] || { echo 'Refusing nonempty directory' >&2; exit 2; }
  cp -R pubspec.yaml pubspec.lock assets "$dest/"
  if [[ -d .dart_tool/hooks_runner/shared/sqlite3/build ]]; then
    mkdir -p "$dest/.dart_tool/hooks_runner/shared/sqlite3"
    cp -R .dart_tool/hooks_runner/shared/sqlite3/build "$dest/.dart_tool/hooks_runner/shared/sqlite3/"
  fi
  rsync -a --exclude Pods --exclude ephemeral --exclude xcuserdata macos/ "$dest/macos/"
  cache=macos/Flutter/ephemeral/reelnest-media
  if [[ -d "$cache" ]]; then
    mkdir -p "$dest/macos/Flutter/ephemeral"
    cp -R "$cache" "$dest/$cache"
  fi
  sed -i '' 's/^PRODUCT_NAME = .*/PRODUCT_NAME = RenderProbe/;s/^PRODUCT_BUNDLE_IDENTIFIER = .*/PRODUCT_BUNDLE_IDENTIFIER = dev.reelnest.renderprobe/' "$dest/macos/Runner/Configs/AppInfo.xcconfig"
  touch "$dest/.render-probe"
fi
mkdir -p "$dest/lib" "$dest/test/support"
cp test/support/video_fixture.dart "$dest/test/support/"
mkdir -p "$dest/tool/macos_render_probe"
cp tool/macos_render_probe/main.dart "$dest/tool/macos_render_probe/"
cp tool/macos_render_probe/*.swift "$dest/macos/Runner/"
cd "$dest"
"$sdk/flutter" pub get --offline
"$sdk/flutter" build macos --release --no-pub -t tool/macos_render_probe/main.dart
app=build/macos/Build/Products/Release/RenderProbe.app
codesign --verify --deep --strict "$app/Contents/Frameworks/App.framework"
if ! codesign --verify --deep --strict "$app"; then
  codesign -dv "$app" 2>&1 | grep -q 'Signature=adhoc'
  codesign --force --sign - --preserve-metadata=identifier,entitlements,flags,runtime "$app"
fi
codesign --verify --deep --strict "$app"
cp "$sdk/cache/engine.stamp" "$dest/.engine"
