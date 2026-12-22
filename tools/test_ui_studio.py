"""Run with python3 tools/test_ui_studio.py. No DST processes are started."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

import ui_studio as studio


class StudioTest(unittest.TestCase):
    def test_bootstrap_only_releases_reported_keys(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(studio.qa,'QA',Path(tmp)), \
                patch.object(studio.qa,'client') as client, patch.object(studio.subprocess,'run') as run:
            records = iter(['MOVE_RIGHT,ACTION',''])
            def report(_):
                (Path(tmp)/'client-output.log').write_text('[00:01]: SHOT_KEYS\t'+next(records)+'\n')
            client.side_effect=report
            studio.qa.release_bootstrap_keys()
            run.assert_called_once_with(['xdotool','key','--delay','180','d','space'],env=studio.qa.ENV,check=True)

    def test_exclusive_capture(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(studio.qa, 'QA', Path(tmp)):
            idle = studio.qa.exclusive(lambda: True)
            with self.assertRaisesRegex(RuntimeError, 'in progress'):
                studio.qa.exclusive(idle)()
            self.assertTrue(idle())

    def test_dependencies(self):
        self.assertEqual(studio.affected([Path('pcworkplan.lua')]), ['jobs','roles','areas'])
        for widget in ('pccompanionprofile', 'pc_live_pet'):
            self.assertEqual(studio.affected([Path(widget + '.lua')]),
                             ['profile', 'talent', 'young', 'growth', 'evolved', 'branches', 'mentor',
                              'gear', 'gear_store', 'skills', 'medals'])
        self.assertEqual(studio.affected([Path('pc_defensepages.lua')]),['defense','defense_active','battle_stock'])
        self.assertEqual(studio.affected([Path('pcgarden.lua')]), ['garden'])
        for shared in ('pc_forge.tex', 'forgeui.lua', 'pcportrait.lua', 'ui_motion.lua'):
            self.assertEqual(studio.affected([Path(shared)]), list(studio.SCENES))
        watched = studio.versions()
        for name in ('widgets/pc_live_pet', 'palcraft/ui_motion'):
            self.assertIsNotNone(watched[studio.ROOT / 'scripts' / (name + '.lua')])

    def test_private_modules_compile(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(studio.qa, 'QA', Path(tmp)), \
                patch.object(studio.qa, 'client') as client:
            studio.reload_ui()
            client.assert_called_once()
            bundle = (Path(tmp) / 'studio-bundle.lua').read_text()
            for name in ('palcraft/ui_motion', 'widgets/pc_live_pet', 'widgets/pccompanionprofile'):
                self.assertIn(f'factories["{name}"] = function(require, ...)', bundle)

    def test_preserve_last_good_images(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(studio.qa, 'QA', Path(tmp)), \
                patch.object(studio.qa, 'client'), patch.object(studio, 'reload_ui'), \
                patch.object(studio.time, 'sleep'), patch.object(studio.subprocess, 'run'):
            root = Path(tmp)
            dest = root / 'studio'

            def capture(color):
                Image.new('RGB', (1280, 800), color).save(root / 'studio-shot.png')
                studio.render(['profile'], dest)
                return json.loads((dest / 'index.json').read_text())['pages']['profile']

            first = capture('white')
            thumb = dest / first['thumbnail']
            with Image.open(thumb) as preview:
                self.assertEqual(preview.size, (512,320))
            self.assertLess(thumb.stat().st_size, 96*1024)
            second = capture('orange')
            self.assertEqual(second['previous'], first['image'])
            self.assertEqual(capture('orange')['previous'], first['image'])
            with self.assertRaises(RuntimeError):
                capture('black')
            saved = json.loads((dest / 'index.json').read_text())['pages']['profile']
            self.assertEqual(saved['image'], second['image'])
            self.assertTrue((dest / first['image']).exists())


if __name__ == '__main__':
    unittest.main()
