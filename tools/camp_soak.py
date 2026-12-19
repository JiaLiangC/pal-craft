#!/usr/bin/env python3
"""Run a silent, isolated DST Master with two test entities, not network clients.

    python3 tools/camp_soak.py [--days 10] [--speed 32] [--retill]
    python3 tools/camp_soak.py --sim-only

Requires the Linux QA host's local installation and PipeWire session. Only the
null renderer is used. The temporary world is deleted; the log is retained.
"""
import argparse
import json
import os
from pathlib import Path
import pwd
import re
import secrets
import signal
import socket
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
DST = Path(os.environ.get("DST_DIR", "/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together"))
# The LAN server silently falls back to 10999 outside 10998-11018.
PORT = 11013
ENGINE_ERRORS = re.compile(
    r"LUA ERROR|Invalid RPC sender list|MISSING ASSET|Could not find anim|Could not find.*(?:pc_|asset)|Error loading mod|"
    r"error calling LoadPrefabFile|Could not preload undefined prefab|Could not load.*pc_|Failed to load.*pc_")
READY = re.compile(r"Sim paused|Running main loop|World generated on build")


def simulations():
    for level, offline, meat in [(n, ratio, 12) for n in (1, 5) for ratio in (0, .8, 1)] + [(1, .8, 0)]:
        config = dict(engine="economy", level=level, offline=offline, meatPerDay=meat, seed=42)
        result = subprocess.run(["lua5.1", "tools/sim/sim_kernel.lua"], cwd=ROOT, input=json.dumps(config),
                                text=True, capture_output=True, timeout=60, check=True)
        data = json.loads(result.stdout)
        print("SOAK_MODEL", json.dumps(dict(config, days=len(data["days"]), day11=data["days"][10]["meals"],
              **{k: data[k] for k in ("workers", "offTicks", "cooked", "missing", "waste", "peakWeek")})), flush=True)
        if (len(data["days"]) != 100 or data["offTicks"] != 200 * offline or data["peakWeek"] > 3
                or any(min(row[k] for k in ("meals", "wood", "stone", "honey")) < -1e-6 for row in data["days"])):
            raise RuntimeError("Model ledger or half-day count inconsistent")
        if meat and data["missing"] > 1e-6 or not meat and (data["missing"] <= 0 or data["cooked"] != 0):
            raise RuntimeError("Unexpected meal balance or negative control")


def audit_audio(pid):
    user = pwd.getpwnam(os.environ.get("DST_AUDIO_USER", "jialiang"))
    command = ["env", f"XDG_RUNTIME_DIR=/run/user/{user.pw_uid}", "pw-dump"]
    if os.getuid() != user.pw_uid:
        command = ["runuser", "-u", user.pw_name, "--", *command]
    graph = json.loads(subprocess.check_output(command, timeout=10))
    streams = [node["id"] for node in graph if node["type"].endswith(":Node")
               and str(node.get("info", {}).get("props", {}).get("application.process.id")) == str(pid)]
    for fd in Path(f"/proc/{pid}/fd").iterdir():
        try:
            if os.readlink(fd).startswith("/dev/snd/"):
                raise RuntimeError("Null renderer opened an ALSA device")
        except FileNotFoundError:
            continue  # Closed between directory listing and readlink.
    if streams:
        raise RuntimeError(f"Null renderer opened PipeWire nodes: {streams}")
    return f"SOAK_AUDIO pid={pid} pipewire_nodes=0 physical_alsa_fds=0"


def prepare(world):
    for port in (PORT, 27079, 8779):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as check:
            check.bind(("", port))
    master = world / "config/soak/Master"
    master.mkdir(parents=True)
    (master.parent / "cluster.ini").write_text(f"""[GAMEPLAY]
game_mode = endless
max_players = 2
pvp = false
pause_when_empty = false
[NETWORK]
cluster_name = PalCraftSoakQA
cluster_password = {secrets.token_hex(12)}
offline_cluster = true
lan_only_cluster = true
[SHARD]
shard_enabled = false
[MISC]
console_enabled = true
""")
    (master / "server.ini").write_text(f"""[NETWORK]
server_port = {PORT}
[STEAM]
master_server_port = 27079
authentication_port = 8779
[SHARD]
is_master = true
name = Master
""")
    (master / "modoverrides.lua").write_text('return { ["pal-craft"] = {enabled = true} }\n')
    (master / "worldgenoverride.lua").write_text("""return {
    override_enabled=true,
    worldgen_preset="SURVIVAL_TOGETHER", settings_preset="SURVIVAL_TOGETHER", overrides={
        world_size="small", autumn="verylongseason", hounds="never", wildfires="never",
        disease_delay="none", petrification="none", deerclops="never", bearger="never" } }
""")


def run_world(world, log, args, reload=False):
    if (DST / "mods/pal-craft").resolve() != ROOT:
        raise RuntimeError("Installed mods/pal-craft must link to this checkout")
    if not reload:
        prepare(world)
    offset = log.seek(0, os.SEEK_END)
    state = None
    audio = []
    env = dict(os.environ, HOME=str(world), XDG_RUNTIME_DIR=str(world), LD_LIBRARY_PATH=str(DST / "bin64/lib64"),
               SDL_AUDIODRIVER="dummy", ALSA_CONFIG_PATH=str(ROOT / "tools/client_audio_null.conf"),
               PULSE_SERVER=f"unix:{world}/no-pulse", PIPEWIRE_REMOTE="no-pipewire")
    cmd = [str(DST / "bin64/dontstarve_dedicated_server_nullrenderer_x64"), "-persistent_storage_root",
           str(world), "-conf_dir", "config", "-cluster", "soak", "-shard", "Master", "-offline",
           "-skip_update_server_mods"]
    with subprocess.Popen(cmd, cwd=DST / "bin64", env=env, stdin=subprocess.PIPE,
                          stdout=log, stderr=subprocess.STDOUT) as proc:
        try:
            deadline = time.monotonic() + 180
            bound = started = complete = False
            with open(log.name, errors="replace") as reader:
                reader.seek(offset)
                while time.monotonic() < deadline:
                    for line in reader:
                        if "RemoteCommandInput:" in line:
                            continue
                        if "SOAK_" in line:
                            print(line.rstrip(), flush=True)
                        if "SOAK_FAIL:" in line or ENGINE_ERRORS.search(line):
                            raise RuntimeError(line.strip())
                        if "Lan Server Started on port:" in line:
                            if not line.strip().endswith(f": {PORT}"):
                                raise RuntimeError(f"Unexpected LAN port: {line.strip()}")
                            bound = True
                        if not started and READY.search(line):
                            if not bound:
                                raise RuntimeError("LAN port not confirmed")
                            audio.append(audit_audio(proc.pid))
                            print(audio[-1], flush=True)
                            params = [0 if reload else args.days, args.speed, args.retill, not args.no_beds, args.garden_only]
                            values = ", ".join(map(json.dumps, params))
                            proc.stdin.write((f'local ok,why=pcall(function() dofile("../mods/pal-craft/tools/camp_soak.lua")'
                                              f'({values}) end); if not ok then print("SOAK_FAIL:",why) end\n').encode())
                            proc.stdin.flush()
                            started = True
                            deadline = time.monotonic() + args.timeout
                        if started and "SOAK_STATE:" in line:
                            state = json.loads(line.split("SOAK_STATE: ", 1)[1])
                        if started and "SOAK_PASS:" in line:
                            if not state:
                                raise RuntimeError("Missing save-state evidence")
                            audio.append(audit_audio(proc.pid))
                            print(audio[-1], flush=True)
                            complete = True
                            proc.stdin.write(b"c_shutdown(false)\n" if reload else b"c_shutdown(true)\n")
                            proc.stdin.flush()
                            deadline = time.monotonic() + 30
                    if proc.poll() is not None:
                        if complete and proc.returncode == 0:
                            log.seek(0, os.SEEK_END)
                            log.write(("\n".join(audio) + "\n").encode())
                            log.flush()
                            return state
                        raise RuntimeError(f"Server exited unexpectedly: {proc.returncode}")
                    time.sleep(.2)
            raise TimeoutError("DST startup, soak or shutdown timed out")
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--days", type=int, default=10, help="natural cycles, without c_skip (5-20)")
    parser.add_argument("--speed", type=int, default=32, help="DST time scale (1-64)")
    parser.add_argument("--retill", action="store_true", help="simulate manual hoeing after harvesting")
    parser.add_argument("--no-beds", action="store_true", help="omit beds as a night recovery control")
    parser.add_argument("--timeout", type=int, default=1800, help="seconds after startup")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--sim-only", action="store_true")
    mode.add_argument("--server-only", action="store_true")
    mode.add_argument("--garden-only", action="store_true", help="skip long farm and run the garden restart check")
    args = parser.parse_args()
    if not (5 <= args.days <= 20 and 1 <= args.speed <= 64 and args.timeout > 0):
        parser.error("Use 5-20 days, speed 1-64 and a positive timeout")
    if not args.server_only and not args.garden_only:
        simulations()
    if not args.sim_only:
        with tempfile.TemporaryDirectory(prefix="palcraft-soak-") as world, \
                tempfile.NamedTemporaryFile(prefix="palcraft-soak-", suffix=".log", delete=False) as log:
            print(f"SOAK_SERVER port={PORT} log={log.name}", flush=True)
            before = run_world(Path(world), log, args)
            after = run_world(Path(world), log, args, reload=True)
            if before != after:
                raise RuntimeError(f"World changed after shutdown and reload: {before} != {after}")
            result = "SOAK_RESTART: PASS; stable state and garden replay checks matched"
            log.write((result + "\n").encode())
            print(result)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    main()
