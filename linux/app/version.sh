#!/bin/bash
# Prints the version or the build number of the Linux app: linuxVersion and
# linuxBuild in linux.dart are their only source.
set -euo pipefail
source="$(dirname "$(readlink -f "$0")")/../../windows/app/lib/linux.dart"
case "${1:-}" in
  version) value="$(sed -n "s/^const linuxVersion = '\([0-9]\{1,3\}\(\.[0-9]\{1,3\}\)\{2\}-[a-z0-9]\{1,12\}\)';$/\1/p" "$source")" ;;
  build) value="$(sed -n 's/^const linuxBuild = \([0-9]\{1,9\}\);$/\1/p' "$source")" ;;
  *) echo 'version.sh version|build' >&2; exit 2 ;;
esac
[ -n "$value" ] || { echo "No $1 in linux.dart" >&2; exit 1; }
echo "$value"
