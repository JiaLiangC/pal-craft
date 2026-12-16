#!/bin/sh
# Launch only a prepared disposable QA cluster, using a private X display and silent sink.
set -eu

: "${DST_INSTALL_DIRECTORY:?Set the installed DST directory}"
: "${PALCRAFT_QA_DIRECTORY:?Set the prepared disposable QA directory}"
: "${PALCRAFT_QA_SINK:?Set a dedicated null PulseAudio sink}"
if ! pw-cli list-objects Node | rg --fixed-strings --quiet "node.name = \"$PALCRAFT_QA_SINK\""; then
    printf 'The dedicated silent audio sink is unavailable.\n' >&2
    exit 1
fi
qa_display=${PALCRAFT_QA_DISPLAY:-:93}
qa_tools_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
qa_pids=""
cleanup() {
    trap - EXIT INT TERM
    for pid in $qa_pids; do kill -TERM "$pid" 2>/dev/null || true; done
    wait || true
}
trap cleanup EXIT INT TERM

Xvfb "$qa_display" -screen 0 1280x800x24 -ac -nolisten tcp >"$PALCRAFT_QA_DIRECTORY/xvfb.log" 2>&1 &
qa_pids="$qa_pids $!"
sleep 1
cd "$DST_INSTALL_DIRECTORY/bin64"
export LD_LIBRARY_PATH="./lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LP_NUM_THREADS=${LP_NUM_THREADS:-6}
export SDL_AUDIODRIVER=dummy
export LIBGL_ALWAYS_SOFTWARE=${LIBGL_ALWAYS_SOFTWARE:-1}
for shard in Master Caves; do
    fifo="$PALCRAFT_QA_DIRECTORY/$shard-console"
    test -p "$fifo" || mkfifo "$fifo"
    (
        exec 3<>"$fifo"
        exec ./dontstarve_dedicated_server_nullrenderer_x64 \
            -persistent_storage_root "$PALCRAFT_QA_DIRECTORY" -conf_dir config \
            -cluster qa -shard "$shard" -offline -skip_update_server_mods <"$fifo"
    ) >"$PALCRAFT_QA_DIRECTORY/$shard-output.log" 2>&1 &
    qa_pids="$qa_pids $!"
done
DISPLAY="$qa_display" PULSE_SINK="$PALCRAFT_QA_SINK" ALSA_CONFIG_PATH="$qa_tools_directory/client_audio_null.conf" \
    SteamAppId=322330 SteamGameId=322330 \
    ./dontstarve_steam_x64 -persistent_storage_root "$PALCRAFT_QA_DIRECTORY" \
    -conf_dir client -offline -console -skip_update_server_mods -w -width 1280 -height 800 \
    >"$PALCRAFT_QA_DIRECTORY/client-output.log" 2>&1 &
client_pid=$!
qa_pids="$qa_pids $client_pid"
printf 'Client QA PID %s on display %s, audio sink %s\n' "$client_pid" "$qa_display" "$PALCRAFT_QA_SINK"
wait "$client_pid"
