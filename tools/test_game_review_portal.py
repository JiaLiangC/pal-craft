"""Focused portal pruning, preflight and rollback tests; no game or capture tests."""
import contextlib
from copy import deepcopy
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import game_review_portal as portal


class PortalPublication(unittest.TestCase):
    def test_native_pose_gallery_rejects_painted_bee_retake(self):
        self.assertNotIn('pigman', portal.LIVE_SIGNATURES)
        self.assertNotIn('beefalo', portal.LIVE_SIGNATURES)
        self.assertIn('rook', portal.LIVE_SIGNATURES)
        clips = {action: dict(expected=action,clip=clip,length=frames/30,custom=False,source='native',
                              bank='bee',skin='pc_bee_skin',level='L1',build='bee_build',facings=4)
                 for action,clip,frames in [('cast','atk',27),('guard','evade',20)]}
        record = dict(evidence=dict(rigs=dict(bee=dict(clips=clips))))
        portal.check_bee_reel(record)
        for action in clips:
            original = clips[action]
            clips[action] = dict(original,source='painted',bank='pc_buddy_bee',custom=True)
            with self.assertRaisesRegex(ValueError, 'cast3'):
                portal.check_bee_reel(record)
            clips[action] = original

    def test_replaced_ui_and_fixed_video_urls_invalidate_browser_cache(self):
        from PIL import Image
        image = self.dest/'motion/fixed.webp'
        video = self.dest/'motion/fixed.mp4'
        Image.new('RGB',(4,4),'red').save(image)
        video.write_bytes(b'first recording')
        museum = portal.Portal(self.dest,[])
        record=dict(id='camp',title='Camp',video='fixed.mp4',poster='fixed.webp')
        before_image=museum.capture('ui.html','fixed.webp','Profile')
        before_video=museum.video('animations.html',record)
        Image.new('RGB',(4,4),'blue').save(image)
        video.write_bytes(b'replacement recording')
        after_image=museum.capture('ui.html','fixed.webp','Profile')
        after_video=museum.video('animations.html',record)
        self.assertNotEqual(before_image,after_image)
        self.assertNotEqual(before_video,after_video)
        self.assertIn('fixed.webp?v=',after_image)
        self.assertIn('fixed.mp4?v=',after_video)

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
        self.assertEqual({p.name for p in (self.dest / 'motion').iterdir()}, self.active | {'index.json','httpd.conf'})
        self.assertEqual((self.dest/'motion/httpd.conf').read_text(), '.mp4:video/mp4\n.json:application/json\n')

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
        with patch.object(portal.Portal, 'build', self.build_fixture), patch.object(portal, 'exchange_trees', side_effect=OSError('install failed')):
            with self.assertRaisesRegex(OSError, 'install failed'):
                portal.publish(self.dest)
        self.assertEqual(before, self.snapshot())

    def test_external_capture_source_is_staged_without_modifying_current_media(self):
        source=Path(self.temporary.name)/'fresh'
        portal.shutil.copytree(self.dest/'motion',source)
        (source/'logger-active.mp4').write_bytes(b'fresh capture')
        before=self.snapshot()
        with patch.object(portal.Portal,'build',side_effect=ValueError('preflight')):
            with self.assertRaisesRegex(ValueError,'preflight'): portal.publish(self.dest,source)
        self.assertEqual(before,self.snapshot())
        with patch.object(portal.Portal,'build',self.build_fixture),contextlib.redirect_stdout(io.StringIO()):
            portal.publish(self.dest,source)
        self.assertEqual((self.dest/'motion/logger-active.mp4').read_bytes(),b'fresh capture')

    def test_live_proof_rejects_audio_routes_pause_overrides_or_failed_verification(self):
        valid=dict(pause_override_used=False,cooldown_verified=True,damage_trail_verified=True,
            audio=[dict(streams=0,routes=[],physical_alsa_fds=0)],audio_failures=[],residual_processes=[],
            logs={key:dict(missing_anim=0,lua_errors=0,tracebacks=0) for key in ('Master','client')})
        proof=self.dest/'motion/capture-evidence.json'
        for field in ('pause_override_used','cooldown_verified','damage_trail_verified','residual_processes','audio_failures'):
            damaged=deepcopy(valid)
            damaged[field]=not valid[field] if isinstance(valid[field],bool) else ['failure']
            proof.write_text(json.dumps(damaged))
            with self.assertRaisesRegex(ValueError,'Live capture failed'): portal.copy_motion(self.dest/'motion',Path(self.temporary.name)/'stage')
        for field,value in (('streams',1),('routes',['auto_null']),('physical_alsa_fds',1)):
            damaged=deepcopy(valid)
            damaged['audio'][0][field]=value
            proof.write_text(json.dumps(damaged))
            with self.assertRaisesRegex(ValueError,'Live capture failed'): portal.copy_motion(self.dest/'motion',Path(self.temporary.name)/'stage')
        for field in ('missing_anim','lua_errors','tracebacks'):
            damaged=deepcopy(valid)
            damaged['logs']['client'][field]=1
            proof.write_text(json.dumps(damaged))
            with self.assertRaisesRegex(ValueError,'Live capture failed'): portal.copy_motion(self.dest/'motion',Path(self.temporary.name)/'stage')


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
