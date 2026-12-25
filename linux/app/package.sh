#!/bin/bash
# Packs the built app into linux/dist: a .deb for Mint, Ubuntu and Debian and a
# .tar.gz with the same files for other systems.
# The package is flit-transfer, because Debian already has another "flit".
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
version="$(app/version.sh version)"
build="$(app/version.sh build)"
bundle=generated/build/linux/x64/release/bundle
name="MOST-Linux-$version-b$build"
[ -x "$bundle/most" ] || { echo 'Build the app first.' >&2; exit 1; }
rm -rf dist
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
umask 022

root="$work/deb"
app="$root/usr/lib/flit-transfer"
mkdir -p "$app" "$root/usr/bin" "$root/usr/share/applications" "$root/usr/share/doc/flit-transfer" "$root/DEBIAN" dist
cp -r "$bundle/." "$app/"
ln -s ../lib/flit-transfer/most "$root/usr/bin/flit-transfer"
mkdir -p "$root/usr/share/icons"
cp -r "$bundle/data/icons/hicolor" "$root/usr/share/icons/"
cp app/pl.majestic.most.desktop "$root/usr/share/applications/"
{
  printf 'Flit (MOST)\nhttps://github.com/3mmajestic/MOST-Project\n\n'
  cat ../LICENSE
  printf '\nThe fonts Bricolage Grotesque and DM Sans are under the SIL Open Font License 1.1.\nTheir texts are in /usr/lib/flit-transfer/data/flutter_assets/fonts.\n'
} > "$root/usr/share/doc/flit-transfer/copyright"
# Plain files, the program and its libraries: nothing else, no odd rights.
find "$root" -type d -exec chmod 755 {} +
find "$root" -type f -exec chmod 644 {} +
chmod 755 "$app/most"

# The oldest glibc that has everything the files ask for.
glibc="$(find "$bundle" -type f \( -name most -o -name '*.so' \) -exec objdump -T {} + |
  grep -o 'GLIBC_[0-9.]*[0-9]' | sort -uV | tail -1 | cut -d_ -f2)"
[ -n "$glibc" ] || { echo 'No glibc version found.' >&2; exit 1; }
echo "Needs glibc $glibc"
cat > "$root/DEBIAN/control" <<CONTROL
Package: flit-transfer
Version: ${version/-/\~}+b$build
Section: net
Priority: optional
Architecture: amd64
Maintainer: 3mmajestic <369495919+3mmajestic@users.noreply.github.com>
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: libc6 (>= $glibc), libstdc++6, libgtk-3-0t64 | libgtk-3-0, libsecret-1-0, libayatana-appindicator3-1, libgl1, libegl1, python3, xdg-utils, zenity | kdialog | qarma
Homepage: https://3mmajestic.github.io/MOST-Website/
Description: Send files and text between devices on the local network
 Flit connects Linux, Windows and Android devices directly, encrypted from end
 to end, without accounts and without a cloud. This is a development version
 without an independent security audit.
CONTROL
# xz: Debian and Ubuntu differ in the default.
dpkg-deb --root-owner-group -Zxz --build "$root" "dist/$name-amd64.deb"

# Not "Flit": people name the folder for received files that, and unpacking
# next to it would mix them with the program.
mkdir "$work/flit-transfer"
cp -r "$app/." "$work/flit-transfer/"
cp ../LICENSE "$work/flit-transfer/LICENSE"
tar --owner=0 --group=0 --numeric-owner --sort=name -C "$work" -czf "dist/$name-x64.tar.gz" flit-transfer
ls -l dist
