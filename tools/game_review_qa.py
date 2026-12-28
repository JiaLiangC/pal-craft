#!/usr/bin/env python3
"""Disposable real DST screenshot session. Never opens screenshot pixels in a UI."""
from __future__ import annotations

import argparse
import fcntl
import functools
import json
import os
import re
from pathlib import Path
import shutil
import signal
import subprocess
import time
import qa_renderer

REPO = Path(__file__).resolve().parents[1]
QA = Path('/tmp/palcraft-client-qa')
RAW = Path('/tmp/palcraft-final-shots-raw')
DST = Path(os.environ.get('DST_DIR', "/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together"))
ENV = dict(os.environ, DISPLAY=':93', SDL_AUDIODRIVER='dummy',
           ALSA_CONFIG_PATH=str(REPO / 'tools/client_audio_null.conf'),
           PULSE_SERVER='unix:' + str(QA / 'no-pulse'),
           PIPEWIRE_REMOTE='palcraft-no-audio', ALSOFT_DRIVERS='null',
           PULSE_SINK='auto_null', XDG_RUNTIME_DIR='/run/user/1000',
           DBUS_SESSION_BUS_ADDRESS='unix:path=/run/user/1000/bus',
           LP_NUM_THREADS='6',
           SteamAppId='322330', SteamGameId='322330')
ENV['LD_LIBRARY_PATH'] = str(DST / 'bin64/lib64')


def exclusive(function):
    """Only one driver can replace the QA command file or change the camera."""
    @functools.wraps(function)
    def run(*args, **kwargs):
        with (QA / 'capture.lock').open('a') as handle:
            try:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as exc:
                raise RuntimeError('Another screenshot or video capture is in progress') from exc
            return function(*args, **kwargs)
    return run


def launch(name, args, stdin=None, env=None):
    with (QA / (name + '-output.log')).open('wb') as log:
        proc = subprocess.Popen(args, cwd=DST / 'bin64', env=env or ENV, stdin=stdin,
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
    prefix = qa_renderer.client_prefix(REPO, ENV)
    library = QA / 'client-audio-null.so'
    subprocess.run(['cc', '-std=c99', '-Wall', '-Wextra', '-Werror', '-shared', '-fPIC',
                    str(REPO / 'tools/client_audio_null.c'), '-ldl', '-o', str(library)], check=True)
    client_env = dict(ENV, LD_PRELOAD=str(library) + (' ' + ENV['LD_PRELOAD'] if ENV.get('LD_PRELOAD') else ''))
    launch('client', [*prefix, str(DST / 'bin64/dontstarve_steam_x64'), '-persistent_storage_root', str(QA),
           '-conf_dir', 'client', '-offline', '-console', '-skip_update_server_mods',
           '-w', '-width', '1280', '-height', '800'], env=client_env)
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


def server_reply(lines, marker):
    """Decode one response from the log slice for a single command."""
    pieces = []
    total = None
    for line in lines:
        _, found, payload = line.partition(marker)
        if not found:
            continue
        payload = payload.strip()
        if payload.startswith("{") and not pieces:
            return json.loads(payload)
        if not payload.startswith("PART "):
            continue
        _, number, data = payload.split()
        position, length = map(int, number.split("/"))
        if position != len(pieces)+1 or total not in (None, length) or not 1 <= position <= length:
            raise ValueError(f"Broken server reply: {marker} {number}")
        total = length
        pieces.append(bytes.fromhex(data))
        if position == total:
            return json.loads(b"".join(pieces))
    raise RuntimeError(f"Missing or incomplete server reply: {marker} ({len(pieces)}/{total})")


def server(command):
    serial = str(time.time_ns())
    wrapped = ('local ok,why=pcall(function() ' + command + ' end); print("SHOT_SERVER", "'
               + serial + '", ok and "OK" or tostring(why))')
    fd = os.open(QA / 'Master-console', os.O_WRONLY | os.O_NONBLOCK)
    try:
        os.write(fd, (wrapped + '\n').encode())
    finally:
        os.close(fd)
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        result = next((line for line in reversed((QA / 'Master-output.log').read_text(errors='replace').splitlines())
                       if 'SHOT_SERVER\t' + serial in line), None)
        if result:
            assert result.rstrip().endswith('OK'), result
            return
        time.sleep(.2)
    raise RuntimeError('Server did not acknowledge console command')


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
    bootstrap = command + '; if TheFrontEnd:GetActiveScreen().name=="ConsoleScreen" then TheFrontEnd:PopScreen() end; TheFrontEnd:HideConsoleLog()'
    subprocess.run(['sh', str(REPO / 'tools/qa_console.sh'), bootstrap], env=ENV, check=True)


def pipewire_graph(output):
    """pw-dump may emit several arrays when the graph changes during a dump.

    Keep every observed object, including transient streams before removal.
    Discarding all but the last array could hide a brief physical audio route.
    """
    decoder, offset, graph = json.JSONDecoder(), 0, []
    output = output.decode() if isinstance(output, bytes) else output
    while offset < len(output):
        if output[offset].isspace():
            offset += 1
            continue
        document, offset = decoder.raw_decode(output, offset)
        if not isinstance(document, list) or any(not isinstance(node, dict) for node in document):
            raise ValueError('Expected PipeWire graph arrays')
        graph.extend(document)
    if not output.strip():
        raise ValueError('Empty PipeWire graph response')
    return graph


def audio(quiet=False):
    owned = json.loads((QA / 'pids.json').read_text())
    pid = owned['client']
    children = Path(f'/proc/{pid}/task/{pid}/children').read_text().split()
    if children:
        pid = int(children[0])
    environ = Path(f'/proc/{pid}/environ').read_bytes().split(b'\0')
    for key in ('SDL_AUDIODRIVER', 'ALSA_CONFIG_PATH', 'PULSE_SINK', 'XDG_RUNTIME_DIR'):
        value = next((x.decode() for x in environ if x.startswith((key + '=').encode())), '')
        assert value == key + '=' + ENV[key], value
        if not quiet:
            print(value)
    graph = pipewire_graph(subprocess.check_output(['runuser', '-u', 'jialiang', '--', 'env',
                     'XDG_RUNTIME_DIR=/run/user/1000', 'pw-dump']))
    observed = [(n['id'], (n.get('info') or {}).get('props', {})) for n in graph
                if n.get('type', '').endswith(':Node') and (n.get('info') or {}).get('props')]
    nodes = dict(observed)
    groups = {owned[key] for key in ('client', 'Master') if key in owned}
    checked = []
    for path in Path('/proc').glob('[0-9]*'):
        try:
            if os.getpgid(int(path.name)) in groups:
                checked.append(int(path.name))
        except ProcessLookupError:
            pass
    streams = {k: v for k, v in observed if str(v.get('application.process.id')) in {str(p) for p in checked}}
    routes = []
    for n in graph:
        if n.get('type', '').endswith(':Link'):
            props = (n.get('info') or {}).get('props', {})
            source = props.get('link.output.node')
            target = props.get('link.input.node')
            if source in streams:
                name = nodes.get(target, {}).get('node.name')
                assert name == 'auto_null', f'Unexpected QA route: {name}'
                routes.append(name)
    fds = []
    for process in checked:
        for path in Path(f'/proc/{process}/fd').glob('*'):
            try:
                fds.append(os.readlink(path))
            except FileNotFoundError:
                pass
    assert not any(p.startswith('/dev/snd/') for p in fds), 'QA opened a physical ALSA device'
    assert not streams and not routes, f'QA must have zero audio streams/routes: {streams}, {routes}'
    report = dict(pid=pid, checked_pids=checked, streams=len(streams), routes=routes, physical_alsa_fds=0,
                  sinks=[v.get('node.name') for v in nodes.values() if v.get('media.class') == 'Audio/Sink'])
    report['renderer'] = renderer()
    (RAW / 'audio-route.json').write_text(json.dumps(report, indent=2))
    if not quiet:
        print(json.dumps(report))
    return report


def renderer():
    name = qa_renderer.from_log(QA / 'client-output.log')
    if ENV.get("PALCRAFT_QA_RENDERER") == "gpu" and qa_renderer.software(name):
        raise RuntimeError("The game did not select the required GPU: " + name)
    return name


def shot(name):
    from PIL import Image
    assert name.replace('_', '').isalnum()
    time.sleep(.2 if name.startswith(('20_', '25_')) else 1)
    client_offset = (QA / 'client-output.log').stat().st_size
    server_offset = (QA / 'Master-output.log').stat().st_size
    server('PCShots.Audit("' + name + '")')
    client('PCShotsClient.Audit("' + name + '")')
    time.sleep(.5)
    audits = json.loads((RAW / 'audits.json').read_text()) if (RAW / 'audits.json').exists() else {}
    audits.pop(name, None)
    pets = []
    def since(path, offset):
        with path.open('rb') as log:
            log.seek(offset)
            return log.read().decode(errors='replace').splitlines()
    for line in since(QA / 'client-output.log', client_offset):
        if 'SHOT_PET_AUDIT {' in line:
            entry = json.loads(line.split('SHOT_PET_AUDIT ', 1)[1].strip())
            if entry['name'] == name:
                pets.append(entry['pet'])
        if 'SHOT_AUDIT {' in line:
            entry = json.loads(line.split('SHOT_AUDIT ', 1)[1].strip())
            audits[entry['name']] = entry
    audits[name]['pets'] = pets
    server_pets = []
    lines = since(QA / 'Master-output.log', server_offset)
    for line in lines:
        if 'SHOT_SERVER_PET {' in line:
            entry = json.loads(line.split('SHOT_SERVER_PET ', 1)[1].strip())
            if entry['name'] == name:
                server_pets.append(entry['pet'])
    entry = server_reply(lines, 'SHOT_SERVER_AUDIT ')
    if entry['name'] != name:
        raise ValueError(f"Unexpected capture reply: {entry['name']} instead of {name}")
    audits[name]['server'] = entry
    audits[name]['server']['pets'] = server_pets
    audits[name]['renderer'] = renderer()
    assert name in audits, 'No current client audit'
    assert audits[name]['screen'] in ('HUD', 'PalCraftManagement', 'PalCraftArchive', 'PalCraftQuickOrders',
                                      'PalCraftGarden'), audits[name]['screen']
    (RAW / 'audits.json').write_text(json.dumps(audits, ensure_ascii=False, indent=2))
    path = RAW / (name + '.png')
    window = subprocess.check_output(['xdotool', 'search', '--onlyvisible', '--class', 'dontstarve'], env=ENV, text=True).splitlines()[0]
    subprocess.run(['xdotool', 'windowraise', window], env=ENV, check=True)
    if name.startswith('25_'):
        server('PCShots.EvolutionFlash()')
        time.sleep(.12)
    subprocess.run(['scrot', '-o', str(path)], env=ENV, check=True)
    with Image.open(path) as image:
        assert image.size == (1280, 800), image.size
        report = dict(size=list(image.size), bytes=path.stat().st_size)
    path.with_suffix('.json').write_text(json.dumps(report, indent=2))
    audit = audits[name]
    print(name, json.dumps(report), 'screen=', audit['screen'], 'page=', audit.get('page'), 'pets=', audit['pet_count'])


def aim(prefab):
    assert re.fullmatch(r'[a-z_]+', prefab)
    time.sleep(1)
    client('for _,e in pairs(Ents) do if e.prefab=="' + prefab + '" then '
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


def release_bootstrap_keys():
    # SDL may miss a release while the console disappears. On the private
    # display only, cycle affected keys once before the first live order.
    controls = {'MOVE_UP':'w','MOVE_DOWN':'s','MOVE_LEFT':'a','MOVE_RIGHT':'d','ACTION':'space'}
    keys = ','.join(f'{name}=CONTROL_{name}' for name in controls)
    for attempt in range(3):
        client('local down={};for key,control in pairs({'+keys+'}) do '
               'if TheInput:IsControlPressed(control) then down[#down+1]=key end end;'
               'print("SHOT_KEYS",table.concat(down,","))')
        lines = (QA / 'client-output.log').read_text(errors='replace').splitlines()
        active = next(line.split(']: SHOT_KEYS',1)[1].strip() for line in reversed(lines) if ']: SHOT_KEYS' in line)
        if not active:
            return
        if attempt == 2:
            raise RuntimeError(f'QA input still active: {active}')
        subprocess.run(['xdotool','key','--delay','180',*(controls[k] for k in active.split(','))],env=ENV,check=True)


def garden_camera():
    log = (QA / 'Master-output.log').read_text(errors='replace')
    x,z = re.findall(r'SHOT_SCENE garden_action\s+([-\d.]+)\s+([-\d.]+)',log)[-1]
    client(f'PCShotsClient.Camera(14,{float(x)},{float(z)})')


def trigger_evolution():
    """Wait for this pig's reveal, not a previous take or an interrupted ritual."""
    path = QA / 'Master-output.log'
    with path.open('rb') as log:
        log.seek(0, os.SEEK_END)
        server('print("SHOT_EVOLUTION_START", PCShots.evolver.GUID); PCShots.TriggerEvolution()')
        deadline = time.monotonic() + 8
        pending, guid = b'', None
        while time.monotonic() < deadline:
            lines = (pending + log.read()).split(b'\n')
            pending = lines.pop()
            for line in lines:
                match = re.search(rb'SHOT_EVOLUTION_(START|REVEALED)\s+(\d+)\s*$', line)
                if not match:
                    continue
                if match[1] == b'START':
                    guid = match[2]
                elif match[2] == guid:
                    return
            time.sleep(.05)
    raise TimeoutError(f'Evolution reveal not observed for the staged pig: {guid!r}')


def wait_garden(offset):
    path = QA / 'Master-output.log'
    start = time.monotonic()
    next_check = start + 14
    while time.monotonic() - start < 43:
        with path.open('rb') as stream:
            stream.seek(offset)
            rows = stream.read().decode(errors='replace').splitlines()
        if any(']: SHOT_GARDEN_ERROR' in line for line in rows):
            raise RuntimeError('Planting failed material or ownership audit')
        if any(']: SHOT_GARDEN_DONE' in line for line in rows):
            server('assert(PCShots.GardenAudit(8)==8)')
            return
        if time.monotonic() >= next_check:
            server('PCShots.GardenFinish()')
            next_check += 8
        time.sleep(.4)
    raise RuntimeError('Could not verify eight real plants in the test world')


def prepare_careers(take=None):
    release_bootstrap_keys()
    server(f'dofile("{REPO}/tools/game_review_garden.lua");dofile("{REPO}/tools/game_review_defense.lua")')
    client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
    subprocess.run(['xdotool','mousemove','15','24'],env=ENV,check=True)
    try:
        if take:
            server('PCShots.GardenCompare()')
            client('local p=PCShotsClient.origin;PCShotsClient.Camera(14,p.x,p.z)')
            time.sleep(1.2)
            take('27_butterfly_scale')
        offset = (QA / 'Master-output.log').stat().st_size
        server('PCShots.ActionGarden()')
        garden_camera()
        wait_garden(offset)
        if take:
            take('28_butterfly_garden')
        server('PCShots.GardenOpen()')
        time.sleep(.8)
        client('PCShotsClient.GardenBook()')
        if take:
            take('13b_ui_D01_flower_book')
    finally:
        client('PCShotsClient.Close();ThePlayer:Show();ThePlayer.HUD:Show()')
    server('PCShots.DefenseTest(true)')
    time.sleep(.85)
    server('assert(PCShots.evidence.defense_silk==1);PCShots.Open()')
    try:
        time.sleep(1.25)
        client('local s=TheFrontEnd:GetActiveScreen();PCShotsClient.guardCamp=assert(s.snapshot);'
               'assert(s.snapshot.defense.active);s:Navigate("defense")')
        if take:
            take('13c_ui_D01_watch')
            client('PCShotsClient.Page("battle_stock")')
            take('14c_ui_D02_battle_stock')
    finally:
        client('PCShotsClient.Close()')
        server('PCShots.DefenseFinish()')


@exclusive
def capture(part=None):
    from publish_game_review import validate_capture
    # The client can still be moving from spawn while the server sets up the camp.
    log = (QA / 'Master-output.log').read_text(errors='replace')
    origins = re.findall(r'SHOT_SCENES_READY\s+\S+\s+([-\d.]+)\s+([-\d.]+)', log)
    if origins:
        x, z = map(float, origins[-1])
        client(f'PCShotsClient.origin=Vector3({x},0,{z})')
    def take(name):
        shot(name)
        validate_capture(name, json.loads((RAW / 'audits.json').read_text())[name])
    def frame(distance=18):
        client('PCShotsClient.Close(); local p=PCShotsClient.origin; PCShotsClient.Camera('
               + str(distance) + ',p.x,p.z)')
        time.sleep(1)
    if part in (None, 'careers'):
        prepare_careers(take)
    if part in (None, 'world', 'lineups'):
        subprocess.run(['xdotool','mousemove','15','24'],env=ENV,check=True)
        for scene, name, distance in (
            ('Tier1','01_pets_tier1_evo_shiny',18),
            ('Ecology','02_pets_rift_and_ecology',18),
            ('Camp','03_buildings_camp_panoramic',24),
            ('Gear','05_gear_paperdolls_and_spheres',18)):
            client('PCShotsClient.Close()')
            server('PCShots.' + scene + '()')
            try:
                client('ThePlayer:Hide();ThePlayer.HUD:Hide()')
                frame(distance)
                server('for _,pet in ipairs(PCShots.pets) do pet.components.talker:ShutUp() end')
                take(name)
            finally:
                client('ThePlayer:Show();ThePlayer.HUD:Show()')
    if part in (None, 'world'):
        server('PCShots.Camp(); PCShots.Districts()')
        time.sleep(1)
        frame(24)
        client('local l=ThePlayer.HUD.controls.pc_district_lines; for _,e in pairs(Ents) do if e.prefab=="pc_dark_terminal" then l.selected=e; break end end')
        server('PCShots.Open()')
        time.sleep(1)
        client('assert(TheFrontEnd:GetActiveScreen().name=="PalCraftManagement");PCShotsClient.Close()')
        server('PCShots.pets[1].components.pal_career:Emote("*在寻找熟悉的身影*",true)')
        take('04_district_lines_and_bubbles')
        server('PCShots.Spawn("researchlab2",-2,0,true); PCShots.player.Physics:Teleport(PCShots.x,0,PCShots.z)')
        frame(22)
        subprocess.run(['xdotool', 'mousemove', '845', '400'], env=ENV, check=True)
        client('local c=ThePlayer.HUD.controls; c.pc_district_lines.selected=nil; c.craftingmenu:Open()')
        time.sleep(.5)
        client('ThePlayer.HUD.controls.craftingmenu.craftingmenu:SelectFilter("EVERYTHING",true)')
        # Let the grid finish selecting its default recipe first.
        time.sleep(.5)
        client('local h=ThePlayer.HUD.controls.craftingmenu; '
               'h.craftingmenu:PopulateRecipeDetailPanel(assert(h.valid_recipes.pc_sphere_shadow or h.valid_recipes.pc_pal_sphere))')
        take('06_crafting_menu_recipes')
        client('ThePlayer.HUD.controls.craftingmenu:Close()')
    if part in (None, 'ui'):
        server('PCShots.Capture()')
        frame(16)
        aim('pigman')
        time.sleep(1)
        take('07_ui_A01_capture_field')
    if part in (None, 'ui', 'panels'):
        frame(22)
        server('PCShots.Camp(); PCShots.Bag(); local q=PCShots; q.player.Physics:Teleport(q.pets[6].Transform:GetWorldPosition()); assert(require("palcraft/quick").Open(q.player,q.pets[6],q.base.components.pal_base_terminal))')
        time.sleep(1)
        # Teleporting interrupts pocket rummaging, so start it once the player has settled.
        server('local q=PCShots; q.bag.components.container:Open(q.player); '
               'q.player.sg:GoToState("start_pocket_rummage",q.bag); '
               'assert(q.bag.components.container:IsOpenedBy(q.player))')
        time.sleep(.5)
        client('local s=TheFrontEnd:GetActiveScreen(); s.root:SetPosition(235,65); '
               'for inst,w in pairs(ThePlayer.HUD.controls.containers) do '
               'if inst.prefab=="pc_sphere_bag" then w:SetPosition(-260,0) end end')
        take('08_ui_A02_bag_and_radial')
        client('PCShotsClient.Close()')
        # The disposable bag automatically reopens when switching screens.
        server('local q=PCShots; q.player.sg:GoToState("idle"); '
               'q.bag.components.container:Close(q.player); q.bag:Remove(); q.bag=nil')
        time.sleep(.5)
        server('local q=PCShots; for _,i in pairs(q.player.components.inventory.itemslots) do if i.components.container then i.components.container:Close(q.player) end end; for i=1,3 do q.pets[i].components.pal_sanity.hunger=20; q.pets[i].components.pal_sanity.mood=15; require("palcraft/activity_log").Needs(q.pets[i]) end')
        client('ThePlayer.HUD.controls.pc_combat_wheel:Begin()')
        time.sleep(1.2)
        take('09_ui_A03_combat_wheel_and_log')
        client('ThePlayer.HUD.controls.pc_combat_wheel:Cancel()')
        server('PCShots.Enrich(); PCShots.Open()')
        time.sleep(1)
        for page, name in (
            ('base','10_ui_B01_camp_home'),('upgrade','11_ui_B02_camp_upgrade_districts'),
            ('pals','12_ui_C01_pet_profile_card'),('jobs','13_ui_D01_work_plan'),
            ('warehouse','14_ui_D02_warehouse_stock'),('bosses','16_ui_F01_boss_ledger_stray_tribute'),
            ('wanderers','16b_stray_visitors'),('tribute','16c_pigking_tribute'),
            ('encyclopedia','16d_species_encyclopedia')):
            client('PCShotsClient.Page("' + page + '")')
            take(name)
            if page == 'pals':
                client('local s=TheFrontEnd:GetActiveScreen();s.controls.profile:OpenDrawer("talent")')
                take('12c_ui_C01_talent')
                client('TheFrontEnd:GetActiveScreen().controls.profile:Back()')
        client('PCShotsClient.Close()')
        server('PCShots.ProfileEvolution()')
        time.sleep(1)
        client('PCShotsClient.Page("pals"); local s=TheFrontEnd:GetActiveScreen(); for _,p in ipairs(s.snapshot.pals) do if p.species_id=="pigman" then s.selected_pal=p.id end end; s:Render(); s.controls.profile.tab=2; s.controls.profile:Render()')
        take('12b_pet_evolution')
        client('PCShotsClient.Close()')
        server('local q=PCShots; local p=q.player; local x,y,z=q.wood.Transform:GetWorldPosition(); '
               'p.components.locomotor:Stop(); p.components.locomotor:SetExternalSpeedMultiplier(p,"qa_chest",0); '
               'p.Physics:Teleport(x,0,z+1.5)')
        try:
            time.sleep(.6)
            server('local q=PCShots; q.wood.components.container:Open(q.player)')
            take('14b_container_buttons')
        finally:
            server('local q=PCShots; q.wood.components.container:Close(q.player); '
                   'q.player.components.locomotor:RemoveExternalSpeedMultiplier(q.player,"qa_chest")')
        server('PCShots.Archive()')
        take('15_ui_E02_archive_squads_nursery')
        client('PCShotsClient.Close()')
        server('PCShots.Incubate()')
        time.sleep(1)
        client('PCShotsClient.Page("facilities")')
        take('15b_nursery_vein')
        client('local s=TheFrontEnd:GetActiveScreen(); s.facility_tab="vein"; s:Render()')
        take('15c_ancient_vein')
        client('PCShotsClient.Close()')
    if part in (None, 'ui'):
        server('PCShots.Camp(); PCShots.Winter()')
        frame(24)
        time.sleep(2)
        take('17_fastforward_winter_camp')
    if part in (None, 'actions'):
        actions = (
            ('ActionChop','18_action_chop_forestry',18),
            ('ActionHaul','19_action_haul_relay',18),
            ('ActionFarm','20_action_plant_farm',18),
            ('ActionGather','21_action_gather_mine',18),
            ('ActionCombat','22_action_combat_skills',18),
            ('ActionSleep','23_action_sleep_rest',16),
            ('ActionSpa','24_action_hotspring_soak',16),
            ('ActionEvolve','25_action_evolution_flash',14),
            ('Compare','26_state_equipped_gear_compare',16))
        for scene, name, distance in actions:
            if scene in ('ActionFarm', 'ActionGather', 'ActionEvolve', 'Compare'):
                subprocess.run(['xdotool', 'mousemove', '40', '40'], env=ENV, check=True)
            frame(distance)
            server('PCShots.' + scene + '()')
            # Capture during the real loading/planting cycle, not after delivery.
            time.sleep({'ActionFarm':2.2, 'ActionHaul':.72, 'ActionSpa':4}.get(scene,1.5))
            if scene=='ActionCombat':
                subprocess.run(['xdotool', 'mousemove', '230', '235'], env=ENV, check=True)
                client('ThePlayer.HUD.controls.pc_combat_wheel:Begin()')
                time.sleep(.35)
                subprocess.run(['xdotool', 'mousemove', '318', '235'], env=ENV, check=True)
            if scene=='ActionEvolve':
                trigger_evolution()
            take(name)
            if scene=='ActionCombat':
                client('ThePlayer.HUD.controls.pc_combat_wheel:Cancel()')


def stop():
    if not QA.is_dir() or QA.is_symlink():
        raise SystemExit('No owned disposable session')
    state = json.loads((QA / 'pids.json').read_text())
    RAW.mkdir(exist_ok=True)
    owned = []
    for name in ('client', 'Master', 'xvfb'):
        pid = state.get(name)
        if pid:
            try:
                cmdline = Path(f'/proc/{pid}/cmdline').read_bytes()
                if not cmdline and Path(f'/proc/{pid}/stat').read_text().rsplit(')', 1)[1].split()[0] == 'Z':
                    continue
                assert (str(QA).encode() in cmdline if name != 'xvfb' else b':93' in cmdline)
                owned.append(pid)
                os.killpg(pid, signal.SIGTERM)
            except FileNotFoundError:
                pass
    time.sleep(2)
    for pid in owned:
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
    parser.add_argument('action', choices=('start', 'restartclient', 'restartserver', 'server', 'client', 'audio', 'shot', 'aim', 'capture', 'stop'))
    parser.add_argument('value', nargs='?')
    args = parser.parse_args()
    if args.action in ('server', 'client', 'shot', 'aim', 'capture'):
        globals()[args.action](args.value)
    else:
        globals()[args.action]()
