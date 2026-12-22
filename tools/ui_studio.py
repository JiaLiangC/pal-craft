"""Native Pal-Craft UI preview. Run in a dedicated tmux window; no HTTP commands."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import time
import traceback

from PIL import Image

import game_review_qa as qa
from preview_portal import thumbnail

ROOT = qa.REPO
TOOLS = ROOT / 'tools'
DEST = Path('/srv/pal-craft-preview/game-review/studio')
MODULES = (
    'palcraft/ui_motion', 'palcraft/forgeui', 'widgets/pcportrait',
    'widgets/pc_live_pet', 'widgets/pccompanionprofile',
    'screens/palmanagementscreen', 'screens/pc_managementpages',
    'screens/pc_operationpages', 'screens/pcworkplan', 'screens/pcarchivescreen',
    'screens/pc_defensepages', 'screens/pcgarden',
)
# title, native page, published screenshot prefix, optional species and test level
SCENES = {
    'profile': ('伙伴详情', 'pals', '12', 'icehound'),
    'talent': ('天赋与适性', 'pals', '12', 'icehound'),
    'young': ('幼年猎犬 · Lv.1', 'pals', '12', 'hound', 1),
    'growth': ('进化前 · 猪人', 'pals', '12b', 'pigman'),
    'evolved': ('进化后 · 猪人', 'pals', '12b', 'pigman'),
    'branches': ('进化条件 · 猪人', 'pals', '12b', 'pigman'),
    'mentor': ('同职对比 · 猎犬', 'pals', '12', 'hound'),
    'gear': ('换装 · 无装备', 'pals', '12', 'bee'),
    'gear_store': ('换装 · 本人授权仓', 'pals', '12', 'pigman'),
    'skills': ('替换技能', 'pals', '12', 'pigman'),
    'medals': ('参战勋章', 'pals', '12', 'pigman'),
    'nursery': ('孵化中', 'facilities', '15b'),
    'pair': ('选择双亲', 'facilities', '15b'),
    'archive': ('伙伴收藏箱', 'archive', '15'),
    'vein': ('远古矿脉', 'facilities', '15c'),
    'base': ('营地总览', 'base', '10'),
    'summary': ('离营摘要', 'summary', '10'),
    'upgrade': ('建造与升级', 'upgrade', '11'),
    'jobs': ('派工与物流', 'jobs', '13'),
    'garden': ('蝴蝶花谱与造景', 'garden', '13b'),
    'defense': ('守卫排班', 'defense', '13'),
    'defense_active': ('遇袭 · 守卫与避险', 'defense', '13c'),
    'battle_stock': ('战备授权', 'battle_stock', '14c'),
    'roles': ('选择工种', 'jobs', '13', 'pigman'),
    'areas': ('选择作业区域', 'jobs', '13', 'pigman'),
    'warehouse': ('仓库与备货', 'warehouse', '14'),
    'limits': ('仓库设置', 'warehouse', '14'),
    'preset': ('备货预设', 'stock_preview', '14'),
    'warehouse2': ('仓库 · 第二页', 'warehouse', '14'),
    'empty': ('仓库 · 空列表', 'warehouse', '14'),
    'bosses': ('首领讨伐录', 'bosses', '16'),
    'wanderers': ('流浪伙伴', 'wanderers', '16b'),
    'tribute': ('猪王贡箱', 'tribute', '16c'),
    'encyclopedia': ('物种图鉴', 'encyclopedia', '16d'),
}


def atomic(path, content):
    temp = path.with_suffix(path.suffix + '.pending')
    temp.write_bytes(content)
    temp.replace(path)


def reload_ui():
    # Compile the real Lua modules together, without invalidating the mod's
    # global package.loaded or mutating the screen currently on display.
    parts = ['local factories = {}']
    for key in MODULES:
        code = (ROOT / 'scripts' / (key + '.lua')).read_text()
        parts.append(f'factories["{key}"] = function(require, ...)\n{code}\nend')
    parts.append('return (function()\n' + (TOOLS / 'ui_studio.lua').read_text() + '\nend)()(factories)')
    bundle = qa.QA / 'studio-bundle.lua'
    atomic(bundle, '\n'.join(parts).encode())
    subprocess.run(['luac', '-p', bundle], check=True)
    qa.client(f'PCShotsClient.studio=assert(dofile("{bundle}"))')


def capture(key, dest, manifest):
    title, page, prefix, *args = SCENES[key]
    start = time.monotonic()
    params = ','.join(map(json.dumps, [key, page, *args]))
    qa.client(f'PCShotsClient.studio.show({params})')
    time.sleep(.32)
    qa.client(f'PCShotsClient.studio.verify("{key}")')
    raw = qa.QA / 'studio-shot.png'
    subprocess.run(['scrot', '-o', str(raw)], check=True, env=qa.ENV)
    with Image.open(raw) as shot:
        if shot.size != (1280, 800) or shot.convert('L').getextrema()[1] < 80:
            raise RuntimeError('Invalid QA capture')
        scratch = qa.QA / 'studio.webp'
        shot.save(scratch, 'WEBP', quality=92, method=4)
    payload = scratch.read_bytes()
    name = key + '-' + hashlib.sha256(payload).hexdigest()[:16] + '.webp'
    current = manifest.get(key, {})
    old = current.get('image')
    previous = old if name != old else current.get('previous')
    atomic(dest / name, payload)
    thumbnail(raw, dest / 'thumb', name)
    ref = next((dest.parent / 'img').glob(prefix + '_*.webp'), None)
    manifest[key] = dict(title=title, image=name, thumbnail='thumb/'+name, previous=previous, updated=int(time.time()),
                         baseline='../img/' + ref.name if ref else None,
                         sample=key in ('gear', 'pair', 'empty', 'upgrade'))
    print(f'{key}: {time.monotonic()-start:.2f}s', flush=True)


def publish(dest, manifest, state):
    data = dict(state=state, time=int(time.time()),
                pages={k: manifest[k] for k in SCENES if k in manifest})
    atomic(dest / 'index.json', json.dumps(data, ensure_ascii=False).encode())


def ensure_thumbnails(dest, manifest):
    for key in SCENES:
        entry = manifest.get(key, {})
        name = entry.get('image')
        if not name or Path(name).name != name or not (dest / name).is_file():
            continue
        if not (dest / 'thumb' / name).is_file():
            thumbnail(dest / name, dest / 'thumb', name)
        entry['thumbnail'] = 'thumb/' + name


def status(message):
    print(message, flush=True)
    current = DEST / 'index.json'
    manifest = json.loads(current.read_text())['pages'] if current.exists() else {}
    publish(DEST, manifest, message)


@qa.exclusive
def render(keys, dest=DEST):
    dest.mkdir(parents=True, exist_ok=True)
    previous = dest / 'index.json'
    manifest = json.loads(previous.read_text())['pages'] if previous.exists() else {}
    try:
        ensure_thumbnails(dest, manifest)
        reload_ui()
        for index, key in enumerate(keys, 1):
            publish(dest, manifest, f'渲染中 {index}/{len(keys)}')
            capture(key, dest, manifest)
    except Exception:
        publish(dest, manifest, '渲染失败，保留最近成功的画面')
        raise
    finally:
        qa.client('PCShotsClient.Close()')
    publish(dest, manifest, '已更新')
    # Keep a grace period for readers of the previous manifest.
    live = {p.get(k) for p in manifest.values() for k in ('image', 'previous')}
    for path in dest.glob('*-????????????????.webp'):
        if path.name not in live and path.stat().st_mtime < time.time()-300:
            (dest / 'thumb' / path.name).unlink(missing_ok=True)
            path.unlink()


def wait_log(name, text, timeout=45):
    deadline = time.monotonic()+timeout
    while time.monotonic() < deadline:
        if text in (qa.QA / (name + '-output.log')).read_text(errors='replace'):
            return
        time.sleep(.4)
    raise RuntimeError(f'{name}: timed out waiting for {text}')


def console(code):
    # Keep simulated typing short and avoid keyboard-layout dependent Lua.
    script = qa.QA / 'studio-init.lua'
    atomic(script, code.encode())
    qa.client(f'dofile("{script}")')

def bootstrap():
    qa.audio()
    wait_log('Master', 'Begin Session:', 100)
    wait_log('client', 'ModIndex: Load sequence finished')
    time.sleep(10)
    for attempt in range(3):
        qa.client('c_connect("127.0.0.1",11018)')
        try:
            wait_log('client', 'Ping response from 127.0.0.1', 6)
            break
        except RuntimeError:
            if attempt == 2:
                raise
    # Offline and modded-server prompts can be separate on a cold Steam launch.
    for _ in range(6):
        if 'Client authenticated:' in (qa.QA/'Master-output.log').read_text(errors='replace'):
            break
        console('for _,s in ipairs(TheFrontEnd.screenstack) do if s.dialog and s.dialog.actions then '
                'for _,b in ipairs(s.dialog.actions.items) do if b.text and b.text:GetString()=="Continue" '
                'then b.onclick() return end end end end')
        try:
            wait_log('Master', 'Client authenticated:', 3)
            break
        except RuntimeError:
            pass
    wait_log('Master', '[Join Announcement]', 65)
    time.sleep(11)
    enter_world()


def enter_world():
    for attempt in range(5):
        console('for _,s in ipairs(TheFrontEnd.screenstack) do if s.name=="LobbyScreen" then '
                  'print("STUDIO_SELECT");s.cb("wilson","wilson_none","","","","");return end end;'
                  'print("STUDIO_WAIT",TheFrontEnd:GetActiveScreen().name)')
        try:
            wait_log('Master', 'Spawning player at:', 6)
            break
        except RuntimeError:
            if attempt == 4:
                raise
    wait_log('client', 'Deserializing tile data')
    time.sleep(6)
    qa.server(f'dofile("{TOOLS}/game_review_scenes.lua")')
    # The player can exist on the server before the frontend accepts console input.
    for attempt in range(3):
        console(f'dofile("{TOOLS}/game_review_client.lua"); '
                'PCShotsClient.origin=ThePlayer:GetPosition();PCShotsClient.Poll()')
        try:
            wait_log('client', 'SHOT_POLL_READY', 5)
            break
        except RuntimeError:
            if attempt == 2:
                raise
    qa.audio()
    qa.prepare_careers()
    save_camp_previews()


def save_camp_previews():
    for action, field, expected in (
        ('PCShots.Camp();PCShots.Enrich();PCShots.Open()', 'savedCamp', 'PalCraftManagement'),
        ('local b=PCShots.base.components.pal_base_terminal;local prev=b.level;b.level=2;'
         'local ok,why=pcall(PCShots.Open);b.level=prev;assert(ok,why)', 'savedUpgrade', 'PalCraftManagement'),
        ('PCShots.Study()', 'studyCamp', 'PalCraftManagement'),
        ('PCShots.ProfileEvolution()', 'savedGrowth', 'PalCraftManagement'),
        ('PCShots.Archive()', 'savedArchive', 'PalCraftArchive'),
        ('PCShots.Incubate()', 'savedNest', 'PalCraftManagement'),
    ):
        qa.server(action)
        time.sleep(1.5)
        qa.client(f'local s=TheFrontEnd:GetActiveScreen();assert(s.name=="{expected}",s.name);'
                  f'PCShotsClient.{field}=assert(s.snapshot);PCShotsClient.Close()')
    qa.client('PCShotsClient.FrameCamp()')
    subprocess.run(['xdotool', 'mousemove', '5', '5'], env=qa.ENV, check=True)


class Session:
    def __init__(self):
        self.pids = {}

    def start(self):
        status('正在启动独立测试存档')
        qa.ENV['LP_NUM_THREADS'] = '2'
        if qa.QA.exists() or Path('/tmp/.X93-lock').exists():
            raise RuntimeError('QA display is already in use')
        qa.start()
        self.pids = json.loads((qa.QA / 'pids.json').read_text())
        bootstrap()

    def signal(self, sig):
        for name in ('client', 'Master'):
            pid = self.pids[name]
            cmd = Path(f'/proc/{pid}/cmdline').read_bytes()
            if str(qa.QA).encode() not in cmd or os.getpgid(pid) != pid:
                raise RuntimeError('Unexpected QA process')
            os.killpg(pid, sig)

    def idle(self):
        # Long stops disconnect RakNet. Leave a short heartbeat window instead.
        try:
            self.signal(signal.SIGSTOP)
            time.sleep(1.5)
        finally:
            self.signal(signal.SIGCONT)
        time.sleep(.18)

    def stop(self):
        if self.pids and (qa.QA / 'pids.json').exists():
            if json.loads((qa.QA / 'pids.json').read_text()) != self.pids:
                raise RuntimeError('Another session replaced the test client')
            qa.stop()
        self.pids = {}


def affected(changes):
    pages = set()
    for path in changes:
        if path.stem == 'pcgarden':
            pages.add('garden')
        elif path.stem == 'pc_defensepages':
            pages.update(('defense','battle_stock'))
        elif path.stem in ('pccompanionprofile', 'pc_live_pet'):
            pages.add('pals')
        elif path.stem == 'ui_motion':
            # ForgeUI also uses the shared tweens on non-profile screens.
            return list(SCENES)
        elif path.stem == 'pcworkplan':
            pages.add('jobs')
        elif path.stem == 'pc_operationpages':
            pages.update(('warehouse', 'stock_preview', 'summary'))
        elif path.stem == 'pcarchivescreen':
            pages.add('archive')
        else:
            return list(SCENES)
    return [key for key, scene in SCENES.items() if scene[1] in pages]


def versions():
    files = [ROOT / 'scripts' / (name+'.lua') for name in MODULES]
    files += [TOOLS / 'ui_studio.lua', TOOLS / 'ui_studio.html']
    files += [ROOT / 'scripts/palcraft/strings.lua']
    for stem in ('pc_forge', 'ui/pc_portraits', 'ui/pc_bosses', 'inventoryimages/pc_items'):
        files += [ROOT / 'images' / (stem+suffix) for suffix in ('.tex','.xml')]
    return {p: p.stat().st_mtime_ns if p.exists() else None for p in files}


def run(args):
    session = Session()
    last = versions()
    selections = [] if args.standby else (args.pages or list(SCENES))
    restart = False
    if args.standby:
        status('正在监听，修改后自动唤醒')
    try:
        while True:
            if selections:
                if restart:
                    session.stop()
                try:
                    if not session.pids:
                        session.start()
                    render(selections)
                except Exception:
                    if not args.watch:
                        raise
                    traceback.print_exc()
                    status('刷新失败，请检查源码和工作台日志')
                    session.stop()
                    if restart:
                        restart = False
                    else:
                        restart = True
                        time.sleep(2)
                        continue
                else:
                    restart = False
                last_render = time.monotonic()
            if not args.watch:
                return
            selections = []
            if session.pids and time.monotonic()-last_render > args.idle:
                session.stop()
                status('引擎已休眠，修改后自动唤醒')
            if session.pids:
                session.idle()
            else:
                time.sleep(1)
            now = versions()
            if last == now:
                continue
            time.sleep(.45)
            now = versions()
            changes = {p for p in now if last[p] != now[p]}
            last = now
            if TOOLS / 'ui_studio.html' in changes:
                atomic(DEST / 'index.html', (TOOLS / 'ui_studio.html').read_bytes())
                changes.remove(TOOLS / 'ui_studio.html')
            restart = any(p.suffix in ('.tex','.xml') or p.name == 'strings.lua' for p in changes)
            selections = affected(changes)
    finally:
        session.stop()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pages', nargs='*', help='Scene names, default: all')
    parser.add_argument('--watch', action='store_true', help='Refresh after UI edits')
    parser.add_argument('--standby', action='store_true', help='Wait for the first edit before starting DST')
    parser.add_argument('--idle', type=int, default=900, help='Seconds until client shutdown')
    args = parser.parse_args()
    if args.standby and (not args.watch or args.pages or not (DEST / 'index.json').is_file()):
        parser.error('--standby requires --watch, an existing gallery and no page arguments')
    if set(args.pages)-SCENES.keys():
        parser.error('Available scenes: '+', '.join(SCENES))
    DEST.mkdir(parents=True, exist_ok=True)
    (ROOT / '.tmp').mkdir(exist_ok=True)
    # Keep native preview logs separate from the audited release captures.
    qa.RAW = ROOT / '.tmp' / 'ui-studio-qa'
    with (ROOT / '.tmp' / 'ui-studio.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if qa.QA.exists():
            parser.error('QA display is already in use')
        atomic(DEST / 'index.html', (TOOLS / 'ui_studio.html').read_bytes())
        signal.signal(signal.SIGTERM, signal.default_int_handler)
        try:
            run(args)
        except KeyboardInterrupt:
            status('预览已停止')
        except Exception:
            status('启动或渲染失败，请检查工作台日志')
            raise


if __name__ == '__main__':
    main()
