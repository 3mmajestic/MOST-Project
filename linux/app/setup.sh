#!/bin/bash
# Makes the Flutter project of the Linux app in linux/generated: Flutter's
# template, the app from windows/app/lib and shared/, and the native window
# from this folder. Run it again to refresh the files after a change.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
root=..
out=generated

[ -d "$out" ] || flutter create --platforms=linux --project-name most --org pl.majestic --no-pub "$out" > /dev/null
rm -f "$out"/lib/*.dart "$out"/test/*.dart
cp "$root"/windows/app/lib/*.dart "$root"/shared/lib/*.dart "$out/lib/"
cp "$root"/windows/app/test/*.dart "$root"/shared/test/*.dart app/test/*.dart "$out/test/"

# The native window. A changed template must be looked at, not guessed.
once() { # file, text that must be there once
  [ "$(grep -cF -- "$2" "$1")" = 1 ] || { echo "The Flutter Linux template changed: review $1 ($2)." >&2; exit 1; }
}
cp app/runner/* "$out/linux/runner/"
runner="$out/linux/runner/CMakeLists.txt"
if ! grep -q flit_shell.cc "$runner"; then
  once "$runner" '  "my_application.cc"'
  once "$runner" 'PRIVATE PkgConfig::GTK)'
  sed -i -e 's|^  "my_application.cc"$|&\n  "flit_shell.cc"|' \
    -e 's|PRIVATE PkgConfig::GTK)|PRIVATE PkgConfig::GTK ${CMAKE_DL_LIBS})|' "$runner"
fi
cmake="$out/linux/CMakeLists.txt"
once "$cmake" 'set(APPLICATION_ID "pl.majestic.most")'
once "$cmake" 'set(BINARY_NAME "most")'
if ! grep -q '/icons"' "$cmake"; then
  printf '\n# The icons of Flit, also for a copy that is not installed.\ninstall(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/icons" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"\n  COMPONENT Runtime)\n' >> "$cmake"
fi
# One source of the icon: the PNG pictures inside the Windows .ico file.
python3 -I - "$root/windows/app/assets/most.ico" "$out/linux/icons" <<'PY'
import pathlib, struct, sys
data = pathlib.Path(sys.argv[1]).read_bytes()
found = 0
for n in range(struct.unpack_from('<H', data, 4)[0]):
    width, height, _, _, _, _, size, start = struct.unpack_from('<BBBBHHII', data, 6 + 16 * n)
    side = width or 256
    picture = data[start:start + size]
    if side not in (16, 24, 32, 48, 64, 128, 256) or not picture.startswith(b'\x89PNG'):
        continue
    folder = pathlib.Path(sys.argv[2], 'hicolor', f'{side}x{side}', 'apps')
    folder.mkdir(parents=True, exist_ok=True)
    (folder / 'pl.majestic.most.png').write_bytes(picture)
    found += 1
if found != 7:
    sys.exit(f'Expected 7 icon sizes, found {found}.')
PY

# The letters of the interface. The template's pubspec ends with "flutter:".
mkdir -p "$out/fonts"
cp "$root"/shared/fonts/*.ttf "$root"/shared/fonts/*.txt "$out/fonts/"
if ! grep -q 'Bricolage Grotesque' "$out/pubspec.yaml"; then
  once "$out/pubspec.yaml" 'uses-material-design: true'
  cat "$root/shared/fonts/fonts.yaml" >> "$out/pubspec.yaml"
fi
cd "$out"
flutter pub add file_picker:8.3.7 desktop_drop:0.5.0 shared_preferences:2.5.3 cryptography:2.7.0 webcrypto:0.6.0 ffi:2.2.0 window_manager:0.5.1 qr_flutter:4.1.0
