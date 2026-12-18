#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
staging=$(mktemp -d "${TMPDIR:-/tmp}/pal-craft-package.XXXXXX")
trap 'rm -rf "$staging"' EXIT HUP INT TERM
mkdir -p "$root/dist" "$staging/pal-craft"
cp "$root/modinfo.lua" "$root/modmain.lua" "$root/modicon.xml" "$root/modicon.tex" "$staging/pal-craft/"
sed '/^## 开发导航$/,$d' "$root/README.md" > "$staging/pal-craft/README.md"
cp -R "$root/scripts" "$root/images" "$root/anim" "$staging/pal-craft/"
cd "$staging"
version=$(sed -n 's/^version = "\([0-9.]*\)"$/\1/p' "$root/modinfo.lua")
test -n "$version"
archive="$root/dist/pal-craft-$version-preview.zip"
if test -e "$archive"; then
    rm "$archive"
fi
zip -qr "$archive" pal-craft -x '*/.DS_Store'
printf 'Development preview source package: %s\n' "$archive"
