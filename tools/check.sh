#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
lua_bin=${LUA_BIN:-lua}
luac_bin=${LUAC_BIN:-luac}
cd "$root"
"$lua_bin" -e 'assert(_VERSION == "Lua 5.1", "DST checks require Lua 5.1")'
rg --files -0 -g '*.lua' -g '!dist/**' . | xargs -0 "$luac_bin" -p
"$lua_bin" tests/run.lua
