"""Run with python3 tools/test_ui_studio.py. No DST processes are started."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

import ui_studio as studio


class StudioTest(unittest.TestCase):
    def test_dependencies(self):
        self.assertEqual(studio.affected([Path('pcworkplan.lua')]), ['jobs','roles','areas'])
        self.assertEqual(studio.affected([Path('pccompanionprofile.lua')]),
                         ['profile', 'young', 'growth', 'evolved', 'branches', 'mentor', 'gear', 'skills', 'medals'])
        for shared in ('pc_forge.tex', 'forgeui.lua', 'pcportrait.lua'):
            self.assertEqual(studio.affected([Path(shared)]), list(studio.SCENES))

    def test_private_modules_compile(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(studio.qa, 'QA', Path(tmp)), \
                patch.object(studio.qa, 'client') as client:
            studio.reload_ui()
            client.assert_called_once()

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
