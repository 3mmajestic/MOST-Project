#!/bin/bash
# Signs the packages in the given folder with the key of the MOST updates.
# KEY_BASE64 (a PKCS#12 file) and KEY_PASSWORD come from the environment. The
# private key only exists in a temporary folder of this script.
set -euo pipefail
here="$(dirname "$(readlink -f "$0")")"
public="$here/../flit-public-key.pem"
version="$("$here/version.sh" version)"
build="$("$here/version.sh" build)"
name="MOST-Linux-$version-b$build"
deb="$name-amd64.deb" tar="$name-x64.tar.gz"
cd "$1"
[ -s "$deb" ] && [ -s "$tar" ] || { echo "No packages of $name." >&2; exit 1; }

umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf '%s' "$KEY_BASE64" | tr -d '\r\n ' | base64 -d > "$work/key.p12"
# A pasted secret can end with a line break; the password does not.
KEY_PASSWORD="$(printf '%s' "$KEY_PASSWORD" | tr -d '\r\n')"
export KEY_PASSWORD
# Newer Java protects the file with PBMAC1, which older OpenSSL cannot check.
# The key is still decrypted with the password.
openssl pkcs12 -in "$work/key.p12" -passin env:KEY_PASSWORD -nocerts -nodes -out "$work/key.pem" 2> /dev/null ||
  openssl pkcs12 -in "$work/key.p12" -passin env:KEY_PASSWORD -nocerts -nodes -nomacver -out "$work/key.pem"
grep -q 'PRIVATE KEY' "$work/key.pem" || { echo 'Could not decrypt the update key.' >&2; exit 1; }
openssl pkey -in "$work/key.pem" -pubout -out "$work/public.pem"
cmp -s "$work/public.pem" "$public" || { echo 'The signing key is not the key of flit-public-key.pem.' >&2; exit 1; }

sum() { sha256sum "$1" | cut -d' ' -f1; }
umask 022
# Binds both files to one version and build, like the Windows manifest.
printf 'product=MOST-Linux\nversion=%s\nbuild=%s\ndeb=%s\ndeb_sha256=%s\ntar=%s\ntar_sha256=%s\n' \
  "$version" "$build" "$deb" "$(sum "$deb")" "$tar" "$(sum "$tar")" > "$name.release"
for file in "$deb" "$tar" "$name.release"; do
  openssl dgst -sha256 -sign "$work/key.pem" -out "$file.sig" "$file"
  openssl dgst -sha256 -verify "$public" -signature "$file.sig" "$file"
done
for file in "$deb" "$tar"; do sha256sum "$file" > "$file.sha256"; done
