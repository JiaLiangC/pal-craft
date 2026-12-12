#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
staging=$(mktemp -d "${TMPDIR:-/tmp}/pal-craft-package.XXXXXX")
trap 'rm -rf "$staging"' EXIT HUP INT TERM
mkdir -p "$root/dist" "$staging/pal-craft"
cp "$root/modinfo.lua" "$root/modmain.lua" "$root/README.md" "$staging/pal-craft/"
cp -R "$root/scripts" "$root/docs" "$staging/pal-craft/"
cd "$staging"
archive="$root/dist/pal-craft-0.4.1-preview.zip"
if test -e "$archive"; then
    rm "$archive"
fi
zip -qr "$archive" pal-craft -x '*/.DS_Store'
printf 'Development preview source package: %s\n' "$archive"
