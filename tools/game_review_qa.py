#!/usr/bin/env python3
"""Disposable real DST screenshot session. Never opens screenshot pixels in a UI."""
from __future__ import annotations

import argparse
import json
import os
import re
from pathlib import Path
import shutil
import signal
import subprocess
import time

REPO = Path(__file__).resolve().parents[1]
QA = Path('/tmp/palcraft-client-qa')
RAW = Path('/tmp/palcraft-shots-raw')
DST = Path(os.environ.get('DST_DIR', "/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together"))
ENV = dict(os.environ, DISPLAY=':93', SDL_AUDIODRIVER='dummy',
           ALSA_CONFIG_PATH=str(REPO / 'tools/client_audio_null.conf'),
           PULSE_SINK='auto_null', XDG_RUNTIME_DIR='/run/user/1000',
           DBUS_SESSION_BUS_ADDRESS='unix:path=/run/user/1000/bus',
           LIBGL_ALWAYS_SOFTWARE='1', LP_NUM_THREADS='6',
           SteamAppId='322330', SteamGameId='322330')
ENV['LD_LIBRARY_PATH'] = str(DST / 'bin64/lib64')


def launch(name, args, stdin=None):
    with (QA / (name + '-output.log')).open('wb') as log:
        proc = subprocess.Popen(args, cwd=DST / 'bin64', env=ENV, stdin=stdin,
                                stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    state = json.loads((QA / 'pids.json').read_text()) if (QA / 'pids.json').exists() else {}
    state[name] = proc.pid
    (QA / 'pids.json').write_text(json.dumps(state))
    print(name, proc.pid, flush=True)
    return proc


def start():
    if QA.exists() or QA.is_symlink() or Path('/tmp/.X93-lock').exists():
        raise SystemExit('QA root or display already exists; refusing to reuse it')
    if (DST / 'mods/pal-craft').resolve() != REPO:
        raise SystemExit('Installed mod must link to this checkout')
    RAW.mkdir(exist_ok=True)
    master = QA / 'config/qa/Master'
    master.mkdir(parents=True)
    (QA / 'client').mkdir()
    (QA / 'client/settings.ini').write_text('[MISC]\nENABLECONSOLE = true\n[GRAPHICS]\nfullscreen = false\ndisplay_id = 0\ndisplay_mode = 1280 x 800\n')
    (master.parent / 'cluster.ini').write_text('''[GAMEPLAY]
game_mode = endless
max_players = 4
pvp = false
pause_when_empty = false
[NETWORK]
cluster_name = PalCraftScreenshotQA
offline_cluster = true
lan_only_cluster = true
[SHARD]
shard_enabled = false
[MISC]
console_enabled = true
''')
    (master / 'server.ini').write_text('[NETWORK]\nserver_port = 11018\n[SHARD]\nis_master = true\nname = Master\n')
    (master / 'modoverrides.lua').write_text('return { ["pal-craft"] = { enabled = true } }\n')
    (master / 'worldgenoverride.lua').write_text('''return { id="SURVIVAL_TOGETHER", location="forest", version=4, override_enabled=true,
worldgen_preset="SURVIVAL_TOGETHER", settings_preset="SURVIVAL_TOGETHER", overrides={
world_size="small", autumn="verylongseason", hounds="never", wildfires="never",
disease_delay="none", petrification="none", deerclops="never", bearger="never" } }
''')
    launch('xvfb', ['/usr/bin/Xvfb', ':93', '-screen', '0', '1280x800x24', '-ac', '-nolisten', 'tcp'])
    fifo = QA / 'Master-console'
    os.mkfifo(fifo)
    fd = os.open(fifo, os.O_RDWR)
    launch('Master', [str(DST / 'bin64/dontstarve_dedicated_server_nullrenderer_x64'),
           '-persistent_storage_root', str(QA), '-conf_dir', 'config', '-cluster', 'qa',
           '-shard', 'Master', '-offline', '-skip_update_server_mods'], fd)
    os.close(fd)
    time.sleep(2)
    restartclient()


def restartclient():
    previous = json.loads((QA / 'pids.json').read_text()).get('client')
    if previous and Path(f'/proc/{previous}').exists():
        os.killpg(previous, signal.SIGTERM)
        time.sleep(1)
        try:
            os.killpg(previous, signal.SIGKILL)
        except ProcessLookupError:
            pass
    if (QA / 'client-output.log').exists():
        shutil.copy2(QA / 'client-output.log', RAW / 'client-previous-attempt.log')
    (QA / 'client-command.lua').write_text('return nil, function() end\n')
    shutil.chown(QA, user='jialiang', group='jialiang')
    for directory, dirs, files in os.walk(QA / 'client'):
        shutil.chown(directory, user='jialiang', group='jialiang')
        for name in files:
            shutil.chown(Path(directory) / name, user='jialiang', group='jialiang')
    launch('client', ['runuser', '-u', 'jialiang', '--', str(DST / 'bin64/dontstarve_steam_x64'), '-persistent_storage_root', str(QA),
           '-conf_dir', 'client', '-offline', '-console', '-skip_update_server_mods',
           '-w', '-width', '1280', '-height', '800'])
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline:
        windows = subprocess.run(['xdotool', 'search', '--onlyvisible', '--class', 'dontstarve'], env=ENV, capture_output=True, text=True)
        if windows.returncode == 0:
            window = windows.stdout.splitlines()[0]
            subprocess.run(['xdotool', 'windowsize', window, '1280', '800', 'windowmove', window, '0', '0'], env=ENV, check=True)
            break
        time.sleep(.25)


def restartserver():
    previous = json.loads((QA / 'pids.json').read_text()).get('Master')
    if previous and Path(f'/proc/{previous}').exists():
        os.killpg(previous, signal.SIGTERM)
        time.sleep(3)
        try:
            os.killpg(previous, signal.SIGKILL)
        except ProcessLookupError:
            pass
    shutil.copy2(QA / 'Master-output.log', RAW / 'Master-previous-attempt.log')
    fifo = os.open(QA / 'Master-console', os.O_RDWR)
    launch('Master', [str(DST / 'bin64/dontstarve_dedicated_server_nullrenderer_x64'),
           '-persistent_storage_root', str(QA), '-conf_dir', 'config', '-cluster', 'qa',
           '-shard', 'Master', '-offline', '-skip_update_server_mods'], fifo)
    os.close(fifo)


def server(command):
    fd = os.open(QA / 'Master-console', os.O_WRONLY | os.O_NONBLOCK)
    try:
        os.write(fd, (command + '\n').encode())
    finally:
        os.close(fd)


def client(command):
    if 'SHOT_POLL_READY' in (QA / 'client-output.log').read_text(errors='replace'):
        serial = str(time.time_ns())
        path = QA / 'client-command.lua'
        pending = path.with_suffix('.pending')
        pending.write_text('return "' + serial + '", function() ' + command + ' end\n')
        pending.replace(path)
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            lines = (QA / 'client-output.log').read_text(errors='replace').splitlines()
            result = next((line for line in reversed(lines) if 'SHOT_COMMAND\t' + serial in line), None)
            if result:
                assert result.rstrip().endswith('OK'), result
                return
            time.sleep(.25)
        raise RuntimeError('Client did not acknowledge console command')
    subprocess.run(['sh', str(REPO / 'tools/qa_console.sh'), command], env=ENV, check=True)


def audio():
    pid = json.loads((QA / 'pids.json').read_text())['client']
    children = Path(f'/proc/{pid}/task/{pid}/children').read_text().split()
    if children:
        pid = int(children[0])
    environ = Path(f'/proc/{pid}/environ').read_bytes().split(b'\0')
    for key in ('SDL_AUDIODRIVER', 'ALSA_CONFIG_PATH', 'PULSE_SINK', 'XDG_RUNTIME_DIR'):
        value = next((x.decode() for x in environ if x.startswith((key + '=').encode())), '')
        assert value == key + '=' + ENV[key], value
        print(value)
    graph = json.loads(subprocess.check_output(['runuser', '-u', 'jialiang', '--', 'env',
                     'XDG_RUNTIME_DIR=/run/user/1000', 'pw-dump']))
    nodes = {n['id']: n.get('info', {}).get('props', {}) for n in graph if n['type'].endswith(':Node')}
    streams = {k: v for k, v in nodes.items() if str(v.get('application.process.id')) == str(pid)}
    routes = []
    for n in graph:
        if n['type'].endswith(':Link'):
            props = n.get('info', {}).get('props', {})
            source = props.get('link.output.node')
            target = props.get('link.input.node')
            if source in streams:
                name = nodes.get(target, {}).get('node.name')
                assert name == 'auto_null', f'Unexpected QA route: {name}'
                routes.append(name)
    fds = [os.readlink(p) for p in Path(f'/proc/{pid}/fd').iterdir()]
    assert not any(p.startswith('/dev/snd/') for p in fds), 'QA opened a physical ALSA device'
    report = dict(pid=pid, streams=len(streams), routes=routes, physical_alsa_fds=0,
                  sinks=[v.get('node.name') for v in nodes.values() if v.get('media.class') == 'Audio/Sink'])
    (RAW / 'audio-route.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report))


def shot(name):
    from PIL import Image, ImageStat
    assert name.replace('_', '').isalnum()
    server('TheWorld:PushEvent("ms_setphase","day"); TheWorld:PushEvent("ms_setclocksegs",{day=16,dusk=0,night=0})')
    time.sleep(1.3 if name.startswith('04_') else 2)
    client('PCShotsClient.Audit("' + name + '")')
    time.sleep(.5)
    audits = json.loads((RAW / 'audits.json').read_text()) if (RAW / 'audits.json').exists() else {}
    for line in (QA / 'client-output.log').read_text(errors='replace').splitlines():
        if 'SHOT_AUDIT {' in line:
            entry = json.loads(line.split('SHOT_AUDIT ', 1)[1].strip())
            audits[entry['name']] = entry
    assert name in audits, 'No current client audit'
    assert audits[name]['screen'] in ('HUD', 'PalCraftManagement', 'PalCraftArchive', 'PalCraftQuickOrders'), audits[name]['screen']
    (RAW / 'audits.json').write_text(json.dumps(audits, ensure_ascii=False, indent=2))
    path = RAW / (name + '.png')
    subprocess.run(['scrot', '-o', str(path)], env=ENV, check=True)
    with Image.open(path) as image:
        assert image.size == (1280, 800), image.size
        gray = image.convert('L')
        stats = ImageStat.Stat(gray)
        regions = [ImageStat.Stat(gray.crop(box)).stddev[0] for box in
                   ((0, 0, 1280, 150), (160, 140, 1120, 690), (0, 650, 1280, 800))]
        assert 12 < stats.mean[0] < 245 and stats.stddev[0] > 18, 'Blank frame'
        report = dict(size=list(image.size), mean=stats.mean[0], variance=stats.var[0], region_stddev=regions)
    path.with_suffix('.json').write_text(json.dumps(report, indent=2))
    audit = audits[name]
    print(name, json.dumps(report), 'screen=', audit['screen'], 'page=', audit.get('page'), 'pets=', audit['pet_count'])


def aim(prefab):
    assert re.fullmatch(r'[a-z_]+', prefab)
    time.sleep(1)
    client('TheCamera:SetTarget(ThePlayer); TheCamera:Snap(); TheCamera.paused=true; for _,e in pairs(Ents) do if e.prefab=="' + prefab + '" then '
           'local p=e:GetPosition(); local x,y=TheSim:GetScreenPos(p.x,1,p.z); '
           'local total,sx,sy=0,0,0; for dy=-36,36,6 do for dx=-36,36,6 do '
           'local hits=TheSim:GetEntitiesAtScreenPoint(x+dx,y+dy); if hits[1]==e then '
           'total=total+1; sx=sx+x+dx; sy=sy+y+dy end end end; '
           'assert(total>0,"No unobscured hit point"); print("SHOT_POINTER",math.floor(sx/total),math.floor(800-sy/total)); break end end')
    line = next(line for line in reversed((QA / 'client-output.log').read_text().splitlines()) if 'SHOT_POINTER\t' in line)
    x, y = map(int, re.search(r'SHOT_POINTER\t(-?\d+)\t(-?\d+)', line).groups())
    assert 0 <= x < 1280 and 0 <= y < 800, (x, y)
    subprocess.run(['xdotool', 'mousemove', str(x), str(y)], env=ENV, check=True)
    print('Pointed at real entity:', prefab, x, y)


def stop():
    if not QA.is_dir() or QA.is_symlink():
        raise SystemExit('No owned disposable session')
    state = json.loads((QA / 'pids.json').read_text())
    for name in ('client', 'Master', 'xvfb'):
        pid = state.get(name)
        if pid:
            try:
                cmdline = Path(f'/proc/{pid}/cmdline').read_bytes()
                assert (str(QA).encode() in cmdline if name != 'xvfb' else b':93' in cmdline)
                os.killpg(pid, signal.SIGTERM)
            except FileNotFoundError:
                pass
    time.sleep(2)
    for name, pid in state.items():
        try:
            os.killpg(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    for path in QA.glob('*-output.log'):
        shutil.copy2(path, RAW / path.name)
    shutil.rmtree(QA)
    print('Stopped owned QA processes and removed disposable storage')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('start', 'restartclient', 'restartserver', 'server', 'client', 'audio', 'shot', 'aim', 'stop'))
    parser.add_argument('value', nargs='?')
    args = parser.parse_args()
    if args.action in ('server', 'client', 'shot', 'aim'):
        globals()[args.action](args.value)
    else:
        globals()[args.action]()
