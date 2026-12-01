#!/bin/zsh
# Kurzbefehle und Siri (S-073): erzeugt Metadata.appintents aus den Konstanten, die der
# Swift-Compiler beim Bauen ablegt (sonst erledigt das Xcode). Aufruf aus build.sh:
#   tools/make_intents.sh <scratch> <Debug|Release> <App>.app
set -euo pipefail
here=${0:A:h:h}
scratch=$1; config=$2; app=$3
obj="$scratch/out/Intermediates.noindex/Pinnwerk.build/$config/Pinnwerk-p.build/Objects-normal/arm64"
[[ -d "$obj" ]] || { echo "make_intents: kein Ordner $obj, Kurzbefehle fehlen"; exit 0; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ls "$obj"/*.swiftconstvalues > "$work/consts.txt"
find "$here/Sources/Pinnwerk" -name '*.swift' > "$work/sources.txt"
xcode=$(xcodebuild -version | awk '/Build version/ {print $3}')
xcrun appintentsmetadataprocessor --output "$work/out" \
  --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
  --module-name Pinnwerk --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$xcode" \
  --platform-family macOS --deployment-target 26.0 --target-triple arm64-apple-macos26.0 \
  --source-file-list "$work/sources.txt" --swift-const-vals-list "$work/consts.txt" --quiet-warnings > "$work/log" 2>&1 \
  || { cat "$work/log"; echo "make_intents: fehlgeschlagen"; exit 1; }
[[ -f "$work/out/Metadata.appintents/extract.actionsdata" ]] || { echo "make_intents: keine Metadaten erzeugt"; exit 1; }
rm -rf "$app/Contents/Resources/Metadata.appintents"
cp -R "$work/out/Metadata.appintents" "$app/Contents/Resources/"
