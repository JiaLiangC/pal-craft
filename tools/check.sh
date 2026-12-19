#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
lua_bin=${LUA_BIN:-lua}
luac_bin=${LUAC_BIN:-luac}
cd "$root"
"$lua_bin" -e 'assert(_VERSION == "Lua 5.1", "DST checks require Lua 5.1")'
rg --files -0 -g '*.lua' -g '!dist/**' . | xargs -0 "$luac_bin" -p
python3 tools/test_pet_encoder.py
python3 tools/test_pet_motion.py
python3 tools/test_woodcut_script.py
python3 tools/test_motion_script.py
python3 tools/test_second_order.py
python3 tools/test_support.py
python3 tools/test_track_motion.py
python3 tools/test_playback.py
python3 tools/test_motion_report.py
python3 tools/check_pet_banks.py
"$lua_bin" tests/run.lua
