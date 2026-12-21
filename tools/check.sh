#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
lua_bin=${LUA_BIN:-lua}
luac_bin=${LUAC_BIN:-luac}
cd "$root"
"$lua_bin" -e 'assert(_VERSION == "Lua 5.1", "DST checks require Lua 5.1")'
rg --files -0 -g '*.lua' -g '!dist/**' . | xargs -0 "$luac_bin" -p
python3 tools/test_pet_encoder.py
python3 tools/test_qa_audio.py
python3 tools/test_fx_pipeline.py
python3 tools/test_sig_anims.py
python3 tools/test_asset_contracts.py
python3 tools/test_pet_motion.py
python3 tools/test_woodcut_script.py
python3 tools/test_motion_script.py
python3 tools/test_second_order.py
python3 tools/test_support.py
python3 tools/test_track_motion.py
python3 tools/test_playback.py
python3 tools/test_motion_report.py
python3 tools/test_qa_geometry.py
python3 tools/test_qa_ink.py
python3 tools/test_qa_rom.py
python3 tools/test_qa_support.py
python3 tools/test_qa_semantic.py
python3 tools/test_motion_review.py
python3 tools/test_optimize_motion.py
python3 tools/test_biped_binding.py
python3 tools/test_biped_gait.py
python3 tools/test_biped_rest.py
python3 tools/test_haft.py
python3 tools/test_rabbit_bind.py
python3 tools/check_pet_banks.py
"$lua_bin" tests/run.lua

# Check the full roster, while enforcing the migrated family independently
# of legacy findings. A supplied A/B reference also blocks other regressions.
set -- --strict-family biped --jobs "${PALCRAFT_QA_JOBS:-3}" --details \
    --out "${PALCRAFT_QA_REPORTS:-$root/.tmp/pet-motion}"
if [ -n "${PALCRAFT_QA_INPUTS:-}" ]; then set -- "$@" --inputs "$PALCRAFT_QA_INPUTS"; fi
if [ -n "${PALCRAFT_QA_BASELINE:-}" ]; then set -- "$@" --baseline "$PALCRAFT_QA_BASELINE"; fi
python3 tools/motion_qa.py "$@"
