#!/bin/bash
# Runs only an offline, disposable dedicated world. Never uses Klei's default root.
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
dst=${DST_DIR:-"/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together"}
qa=/tmp/palcraft-dst-qa
log=${DST_E2E_LOG:-/tmp/palcraft-dst-e2e.log}
pid=
if [[ -e "$qa" || -L "$qa" ]]; then
    echo "Refusing to reuse existing disposable root: $qa" >&2
    exit 1
fi
if [[ $(readlink -f "$dst/mods/pal-craft") != "$root" ]]; then
    echo "Expected $dst/mods/pal-craft to link to $root" >&2
    exit 1
fi
mkdir -p "$qa/config/qa/Master"
cleanup() {
    if [[ -n "$pid" ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    exec 3>&- 3<&- || true
    rm -rf -- "$qa"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
cat > "$qa/config/qa/cluster.ini" <<'EOF'
[GAMEPLAY]
game_mode = survival
max_players = 4
pvp = false
pause_when_empty = false
[NETWORK]
cluster_name = PalCraftQA
offline_cluster = true
lan_only_cluster = false
[SHARD]
shard_enabled = false
[MISC]
console_enabled = true
EOF
cat > "$qa/config/qa/Master/server.ini" <<'EOF'
[NETWORK]
server_port = 11016
[SHARD]
is_master = true
name = Master
EOF
cat > "$qa/config/qa/Master/modoverrides.lua" <<'EOF'
return { ["pal-craft"] = { enabled = true } }
EOF
cat > "$qa/config/qa/Master/worldgenoverride.lua" <<'EOF'
return { id = "SURVIVAL_TOGETHER", name = "PalCraftQA", desc = "Disposable E2E",
    location = "forest", version = 4, override_enabled = true, worldgen_preset = "SURVIVAL_TOGETHER",
    settings_preset = "SURVIVAL_TOGETHER", overrides = {
        world_size = "small", start_location = "default", task_set = "default",
        autumn = "verylongseason", hounds = "never", wildfires = "never",
        disease_delay = "none", petrification = "none" } }
EOF
mkfifo "$qa/console"
exec 3<> "$qa/console"
cd "$dst/bin64"
SDL_AUDIODRIVER=dummy ALSA_CONFIG_PATH="$root/tools/client_audio_null.conf" \
    PULSE_SERVER="unix:$qa/no-pulse" PIPEWIRE_REMOTE=no-pipewire \
    LD_LIBRARY_PATH="./lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    ./dontstarve_dedicated_server_nullrenderer_x64 \
    -persistent_storage_root "$qa" -conf_dir config -cluster qa -shard Master \
    -offline -skip_update_server_mods < "$qa/console" > "$log" 2>&1 &
pid=$!
deadline=$((SECONDS + 180))
until rg -q 'Sim paused|Running main loop|World generated on build' "$log"; do
    if rg -q 'LUA ERROR|Error loading mod|error calling LoadPrefabFile' "$log" || ! kill -0 "$pid" 2>/dev/null || ((SECONDS > deadline)); then
        tail -n 65 "$log"
        exit 1
    fi
    sleep 1
done
PYTHONPATH="$root/tools" python3 -c 'import sys, camp_soak; print(camp_soak.audit_audio(int(sys.argv[1])))' "$pid"
printf '%s\n' 'print("E2E_CONSOLE_READY", TheWorld ~= nil)' >&3
printf '%s\n' 'dofile("../mods/pal-craft/tools/blueprint_e2e_check.lua")' >&3
deadline=$((SECONDS + ${DST_E2E_TIMEOUT:-600}))
until rg -q 'E2E_SUMMARY: passed=[0-9]+ failed=[0-9]+' "$log"; do
    if ! kill -0 "$pid" 2>/dev/null || ((SECONDS > deadline)); then
        tail -n 80 "$log"
        exit 1
    fi
    sleep 1
done
rg 'E2E_(PASS|FAIL|DETAIL|SUMMARY|ENGINE)' "$log"
if rg -n 'LUA ERROR|Invalid RPC sender list|Stale Component Reference|MISSING ASSET|Could not find anim|Could not find.*(pc_|asset)|Error loading mod|error calling LoadPrefabFile|Could not preload undefined prefab|Could not load.*pc_|Failed to load.*pc_' "$log"; then
    echo 'E2E_ENGINE: FAIL engine diagnostics (see log)'
    exit 1
fi
rg -q 'E2E_SUMMARY: passed=[0-9]+ failed=0[[:space:]]*$' "$log"
for scenario in {01..13}; do rg -q "E2E_PASS: T$scenario " "$log"; done
echo "E2E_ENGINE: PASS; log=$log"
