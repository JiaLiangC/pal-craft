#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
staging=$(mktemp -d "${TMPDIR:-/tmp}/pal-craft-package.XXXXXX")
trap 'rm -rf "$staging"' EXIT HUP INT TERM
mkdir -p "$root/dist" "$staging/pal-craft"
cp "$root/modinfo.lua" "$root/modmain.lua" "$staging/pal-craft/"
cp "$root/docs/GUIDE-0.6.md" "$staging/pal-craft/README.md"
cp -R "$root/scripts" "$root/images" "$root/anim" "$staging/pal-craft/"
mkdir "$staging/pal-craft/docs"
cp "$root/docs/UI-0.5.md" "$root/docs/GUIDE-0.4.md" "$root/docs/TRAITS_CATALOG.md" "$root/docs/WORK-JOBS-0.5.1.md" "$staging/pal-craft/docs/"
cd "$staging"
archive="$root/dist/pal-craft-0.6.0-preview.zip"
if test -e "$archive"; then
    rm "$archive"
fi
zip -qr "$archive" pal-craft -x '*/.DS_Store'
printf 'Development preview source package: %s\n' "$archive"
