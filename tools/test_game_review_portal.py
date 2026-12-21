"""Focused portal pruning, preflight and rollback tests; no game or capture tests."""
import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import game_review_portal as portal


class PortalPublication(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='palcraft-portal-test-')
        self.addCleanup(self.temporary.cleanup)
        self.dest = Path(self.temporary.name) / 'gallery'
        motion = self.dest / 'motion'
        motion.mkdir(parents=True)
        keys = ('logger garden guard chop haul farm gather fish combat sleep spa evolve pigman_fx'.split()
                + [f'cast{i}' for i in range(1, 10)])
        records = [dict(id=key, video=f'{key}-active.mp4', poster=f'{key}-active.webp') for key in keys]
        files = {r[field] for r in records for field in ('video', 'poster')}
        files.update(r[field] for r in portal.LIVE for field in ('video', 'poster'))
        files.update(name for name, _, _ in portal.UI)
        files.add('wave12-camp-night.webp')
        self.active = files
        for name in files:
            (motion / name).write_bytes(b'fixture')
        (motion / 'index.json').write_text(json.dumps(records), encoding='utf-8')
        (motion / 'cast1-old.mp4').write_bytes(b'obsolete')
        (self.dest / 'index.html').write_text('old portal', encoding='utf-8')
        (self.dest / 'studio').mkdir()
        (self.dest / 'studio/old.html').write_text('obsolete', encoding='utf-8')

    @staticmethod
    def build_fixture(instance):
        (instance.stage / 'index.html').write_text('<html><body>new portal</body></html>', encoding='utf-8')
        return dict(fixture=True)

    def snapshot(self):
        return {p.relative_to(self.dest).as_posix(): p.read_bytes() for p in self.dest.rglob('*') if p.is_file()}

    def test_rebuild_prunes_legacy_and_only_keeps_active_media(self):
        with patch.object(portal.Portal, 'build', self.build_fixture), contextlib.redirect_stdout(io.StringIO()):
            portal.publish(self.dest)
            first = self.snapshot()
            portal.publish(self.dest)
        self.assertEqual(first, self.snapshot())
        self.assertFalse((self.dest / 'studio').exists())
        self.assertEqual({p.name for p in (self.dest / 'motion').iterdir()}, self.active | {'index.json'})

    def test_failed_preflight_preserves_previous_portal(self):
        before = self.snapshot()
        with patch.object(portal.Portal, 'build', side_effect=ValueError('preflight')):
            with self.assertRaisesRegex(ValueError, 'preflight'):
                portal.publish(self.dest)
        self.assertEqual(before, self.snapshot())
        self.assertFalse(list(self.dest.parent.glob('.game-review-stage-*')))

    def test_missing_media_preserves_previous_portal(self):
        (self.dest / 'motion/logger-active.mp4').unlink()
        before = self.snapshot()
        with self.assertRaisesRegex(ValueError, 'Missing or unsafe'):
            portal.publish(self.dest)
        self.assertEqual(before, self.snapshot())

    def test_switch_failure_rolls_back(self):
        before = self.snapshot()
        rename = portal.os.rename

        def fail_install(source, target):
            if Path(source).name == 'site':
                raise OSError('install failed')
            rename(source, target)

        with patch.object(portal.Portal, 'build', self.build_fixture), patch.object(portal.os, 'rename', fail_install):
            with self.assertRaisesRegex(OSError, 'install failed'):
                portal.publish(self.dest)
        self.assertEqual(before, self.snapshot())


class PortalLinks(unittest.TestCase):
    def test_fragments_missing_files_and_unreachable_pages_fail(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / 'index.html').write_text('<a href="detail.html#missing">detail</a><img src="absent.png">')
            (folder / 'detail.html').write_text('<h1 id="present">detail</h1>')
            (folder / 'orphan.html').write_text('orphan')
            with self.assertRaises(ValueError) as caught:
                portal.verify_site(folder)
            for message in ('missing fragment', 'absent.png', 'Unreachable page'):
                self.assertIn(message, str(caught.exception))

    def test_forbidden_display_term_fails(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / 'index.html').write_text('\u5f02\u8272', encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'Forbidden gallery terminology'):
                portal.verify_site(folder)


if __name__ == '__main__':
    unittest.main()
