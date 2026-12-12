#!/bin/sh
set -eu
display=${PALCRAFT_QA_DISPLAY:-:93}
case "$display" in :93|:94|:95) ;; *) printf 'Use a private QA display.\n' >&2; exit 1 ;; esac
export DISPLAY="$display"
window=$(xdotool search --onlyvisible --class dontstarve | head -n 1)
test -n "$window"
xdotool windowfocus "$window" sleep .3 keydown grave sleep .3 keyup grave sleep .3 \
    type --clearmodifiers --delay 15 "$1"
xdotool keydown Return sleep .3 keyup Return sleep .5
