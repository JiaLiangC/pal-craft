#!/usr/bin/env python3
"""Publish the curated game-review portal; capture auditing remains importable."""
from __future__ import annotations

import argparse
from pathlib import Path


PAGES = {
    '10_ui_B01_camp_home': 'base', '11_ui_B02_camp_upgrade_districts': 'upgrade',
    '12_ui_C01_pet_profile_card': 'pals', '12b_pet_evolution': 'pals',
    '12c_ui_C01_talent': 'pals', '13c_ui_D01_watch': 'defense', '14c_ui_D02_battle_stock': 'battle_stock',
    '13_ui_D01_work_plan': 'jobs', '14_ui_D02_warehouse_stock': 'warehouse',
    '15b_nursery_vein': 'facilities', '15c_ancient_vein': 'facilities',
    '16_ui_F01_boss_ledger_stray_tribute': 'bosses', '16b_stray_visitors': 'wanderers',
    '16c_pigking_tribute': 'tribute', '16d_species_encyclopedia': 'encyclopedia',
}


def publish_pigman(source, dest):
    """Publish the native pose boards without replacing unrelated exhibits."""
    import json
    import os
    import re
    import shutil
    import tempfile
    from game_review_portal import Artwork, Portal, ROOT, SWINE_SHEETS, copy_pigman, exchange_trees, verify_site

    source = source.resolve()
    if dest.is_symlink() or not (dest/'index.html').is_file():
        raise ValueError('Expected an existing gallery directory')
    dest = dest.resolve()
    if dest == ROOT or ROOT in dest.parents or dest in ROOT.parents:
        raise ValueError('Publish outside the source repository')
    with tempfile.TemporaryDirectory(prefix='.pigman-review-', dir=dest.parent) as temporary:
        stage = Path(temporary) / 'site'
        # Exclude all outputs before linking: writes must never touch the live tree.
        replaced = {'index.html', 'animations.html', 'art.html', 'pigman', 'outfits.html',
                    'outfits/pigman0.webp', 'outfits/outfits.json', 'assets/catalog.json',
                    'art/pet/pigman.html', 'art/pet/pigman_forest_foreman.html'}
        def exclude(folder, names):
            parent = Path(folder).relative_to(dest)
            return [name for name in names if (parent/name).as_posix() in replaced or
                    (parent.as_posix() in ('art/raw/pets_hd','art/thumb/pets_hd') and name.startswith('pigman_'))]
        shutil.copytree(dest, stage, ignore=exclude, copy_function=os.link, symlinks=True)
        digest = copy_pigman(source, stage/'pigman')
        if (dest/'outfits/outfits.json').is_file():
            outfits = json.loads((dest/'outfits/outfits.json').read_text())
            outfits['pc_swine_contract'] = json.loads((stage/'pigman/native.json').read_text())['contract']
            (stage/'outfits/outfits.json').write_text(json.dumps(outfits, indent=2)+'\n')
            shutil.copyfile(stage/'pigman/native.webp', stage/'outfits/pigman0.webp')
        portal = Portal(stage, [])
        portal.pigman_page()
        if portal.outfits:
            portal.outfit_page()
        catalog = json.loads((dest/'assets/catalog.json').read_text())
        portal.art = {row['source']: Artwork(**row) for row in catalog['originals']
                      if not row['source'].startswith('pets_hd/pigman_')}
        portal.export_art(only=SWINE_SHEETS)
        portal.pet_catalog()
        portal.pet_details(only='pigman')
        old = catalog['counts'].copy()
        counts = portal.counts()
        catalog['originals'] = [vars(item) for item in portal.art.values()]
        for key in ('pets', 'originals'):
            catalog['counts'][key] = counts[key]
        (stage/'assets/catalog.json').write_text(json.dumps(catalog, ensure_ascii=False, indent=2)+'\n')
        art = (dest/'art.html').read_text()
        for key, unit in [('pets','张原图'), ('originals','张独立全分辨率 PNG')]:
            art = art.replace(f'{old[key]} {unit}', f'{counts[key]} {unit}')
        (stage/'art.html').write_text(art)
        text = (dest/'index.html').read_text()
        text = re.sub(r'<p><a href="pigman/index.html">[^<]*</a></p>', '', text)
        nav = '<a href="pigman/index.html">猪人</a>'
        if nav not in text:
            anchor = '<a href="index.html" aria-current="page">总览</a>'
            if text.count(anchor) != 1:
                raise ValueError('Cannot find gallery navigation')
            text = text.replace(anchor, anchor + nav)
        text = text.replace(f'{old["originals"]} 张 PNG 原图', f'{counts["originals"]} 张 PNG 原图')
        for page, html in [('index.html', text), ('animations.html', (dest/'animations.html').read_text())]:
            html = re.sub(r'<p id="swine-version".*?</p>', '', html)
            html = re.sub(r'(<p class="intro">.*?</p>)', r'\1'+portal.pigman_notice(), html, count=1)
            (stage/page).write_text(html)
        checks = verify_site(stage)
        exchange_trees(stage, dest)
    print(json.dumps(dict(destination=str(dest/'pigman'), sheet=digest, verification=checks)))


def _validate_skin(audit, guid, species, level, stage, form):
    # Check the live actor independently; neither the other pet nor the fallback
    # may stand in for a missing branch skin.
    matches = [p for p in audit['server']['pets'] if p['guid'] == guid]
    visible = [p for p in audit['pets'] if p['species'] == species and p['level'] == level]
    assert guid and len(matches) == len(visible) == 1, (guid, matches, visible)
    pet = matches[0]
    for actor in (pet, visible[0]):
        assert actor['species'] == species and actor['level'] == level and actor['stage'] == stage, actor
        assert actor['shiny'] is False and actor['everstone'] is False, actor
    assert pet['form'] == form, pet
    suffix = '' if form == 'base' else '_' + form
    if species == 'butterfly':
        # This comparison currently uses two finished, two-facing banks.
        # A temporary ritual pose may not stand in for either live butterfly.
        expected = f'pc_buddy_{species}{suffix}'
        assert pet['painted'] and not pet['ritual'] and not pet.get('skin'), pet
        assert pet['build'] == pet['bank'] == pet['render_build'] == expected, pet
        assert pet['animation'] == 'idle', pet
        return
    skin = f'pc_{species}{suffix}_skin'
    # The ceremony keeps the original bank. Its flash must never cover up
    # an incorrect body or a temporary fallback to the previous form.
    assert not pet['painted'] and pet['bank'] == species, pet
    assert pet['build'] == pet['skin'] == skin, pet
    assert pet['render_build'] == {'pigman':'pig_build','bee':'bee_build'}.get(species,skin), pet


def validate_chop(proof, *, foreman):
    skin = 'pc_pigman_forest_foreman_skin' if foreman else 'pc_pigman_skin'
    actor, tree = proof.get('chop_actor'), proof.get('chop_target')
    hits = proof.get('chop_hits', [])
    if (not actor or not tree or not hits or len(hits) != len(proof['strikes'])
            or proof.get('desync') or proof['contacts']['chop'] != len(hits)):
        raise ValueError('Missing real tree or unsynchronised work contacts')
    for hit, frame in zip(hits, proof['strikes'], strict=True):
        expected = dict(id=actor, target=tree, clip='atk', frame=13, facings=4, level='L1',
                        source='native', bank='pigman', build='pig_build', skin=skin,
                        painted=False, empty=True, head='pc_foreman_mane' if foreman else 'pc_ear_knot')
        if frame != 13 or any(hit.get(k) != v for k,v in expected.items()):
            raise ValueError(f'Wrong native work contact: {hit}')


def validate_capture(name, audit):
    if 9 <= int(name[:2]) <= 16:
        assert not audit.get('bag_open'), f"Sphere bag obscures {name}"
    assert 14 <= audit['distance'] <= 24 and abs(audit['pitch'] - 32) < .1, name
    if name[:2] not in ('03', '04', '17'):
        assert audit['distance'] <= 22, name
    if name[:2] in ('01', '02', '05', '18', '19', '20', '21', '22', '23', '24', '25', '26'):
        assert audit['distance'] <= 18, name
    assert not audit['rain'] and not audit['snow'], name
    assert audit['phase'] == ('night' if name.startswith('23_') else 'day'), name
    assert all(p['animation_length'] > 0 for p in audit['pets']), name
    assert audit['screen'] in ('HUD', 'PalCraftManagement', 'PalCraftArchive', 'PalCraftQuickOrders', 'PalCraftGarden'), (name, audit['screen'])
    if name in PAGES:
        assert audit['screen'] == 'PalCraftManagement' and audit['page'] == PAGES[name], name
        assert audit['buttons'] >= 5 and audit['widgets'] > 30, name
    if name.startswith('01_'):
        assert audit['visible_pets'] == audit['pet_count'] == 18 and audit['shiny_pets'] == 6
    elif name.startswith('02_'):
        assert audit['visible_pets'] == audit['pet_count'] == 15 and audit['shiny_pets'] >= 4
    elif name.startswith('04_'):
        assert audit['screen'] == 'HUD' and audit['bubbles'] > 0 and audit['line_dots'] > 0
        assert all(audit['district_links'].get(k, 0) > 0 for k in ('bonus', 'hidden', 'conflict'))
    elif name.startswith('05_'):
        assert audit['visible_pets'] == audit['equipped_pets'] == 7
    elif name.startswith('06_'):
        assert audit['crafting'] and audit.get('recipe', '').startswith('pc_')
    elif name.startswith('07_'):
        assert audit['capture_hint']
    elif name.startswith('08_'):
        assert audit['screen'] == 'PalCraftQuickOrders' and audit['radial'] and audit['bag_open']
    elif name.startswith('09_'):
        assert audit['wheel'] and audit['event_entries'] >= 3
    elif name.startswith('14b_'):
        assert audit['native_buttons']
    elif name.startswith('15_ui'):
        assert audit['screen'] == 'PalCraftArchive'
    elif name.startswith('17_'):
        assert audit['season'] == 'winter' and audit['pet_count'] >= 8
    elif name.startswith('12b_'):
        assert audit['profile']['level'] == 20 and audit['profile']['can_evolve'] and audit['profile']['tab'] == 2
    elif name.startswith('15b_'):
        assert audit['nursery']['locked'] and audit['vein']['durability'] == 70
    evidence = audit['server']['evidence']
    pets = audit['server']['pets']
    if name.startswith('12c_'):
        assert audit['profile'].get('drawer') == 'talent'
    elif name.startswith(('13b_', '28_')):
        assert evidence['garden_expected'] == evidence['garden_plants'] == 8
        assert evidence['garden_seeds'] == evidence['garden_petals'] == 8
        if name.startswith('13b_'):
            assert audit['screen'] == 'PalCraftGarden'
            assert audit['garden'] == dict(planted=8, total=8, remaining=4, kind='hive')
        else:
            assert audit['screen'] == 'HUD' and audit['visible_pets'] == 1
    elif name.startswith(('13c_', '14c_')):
        assert evidence['defense_silk'] == 1 and evidence['defense_engaged'] == 2
        assert audit['watch']['active'] and audit['watch']['engaged'] == 2
    elif name.startswith('27_'):
        assert audit['screen'] == 'HUD' and audit['visible_pets'] == 2
        assert evidence['wild'] == 'butterfly' and evidence['garden_base'] == 'pc_buddy_butterfly'
        assert evidence['garden_evolved'] == 'pc_buddy_butterfly_flower_rambler'
        assert evidence['garden_base_guid'] != evidence['garden_evolved_guid']
        _validate_skin(audit, evidence['garden_base_guid'], 'butterfly', 1, 'stage1', 'base')
        _validate_skin(audit, evidence['garden_evolved_guid'], 'butterfly', 12, 'evolved', 'flower_rambler')
    if name.startswith('18_'):
        assert evidence['initial_work'] > 1
        validate_chop(evidence, foreman=True)
        assert any(p['guid'] == evidence['chop_actor'] and p.get('job') == p.get('logical') == 'chop'
                   and p['state'] == 'work' and p['form'] == 'forest_foreman'
                   and p['render_build'] == 'pig_build' and p['skin'] == 'pc_pigman_forest_foreman_skin'
                   and (p['animation'], p['facings']) == ('atk', 4)
                   for p in pets)
    elif name.startswith('19_'):
        assert evidence.get('loaded') == 12 and any(p['species'] == 'beefalo'
            and p['render_build'] == 'beefalo_build' and p['skin'] == 'pc_gilt'
            and p.get('cargo') == 'log' and p['state'] in ('walk','run')
            and p['cargo_count'] == 12 and p['cargo_layer'] == 'slot_cargo' for p in pets)
    elif name.startswith('20_'):
        assert evidence.get('plant', 0) > 0 and evidence.get('harvest', 0) > 0 and any(p.get('job') in ('tend','water') for p in pets)
    elif name.startswith('21_'):
        assert evidence.get('mine', 0) > 0 and evidence.get('gather', 0) > 0
    elif name.startswith('22_'):
        assert evidence.get('hits', 0) > 0 and len(pets) == 3 and audit['wheel']
        assert set(evidence.get('attackers', {})) == {'hound', 'firehound', 'icehound'}
    elif name.startswith('23_'):
        assert evidence.get('fed') and sum(p['animation'] == 'sleep_loop' for p in pets) >= 2
    elif name.startswith('24_'):
        assert evidence.get('recovered') and sum(p['sleeping'] for p in pets) == 3
    elif name.startswith('25_'):
        assert evidence['evolved'] is True
        _validate_skin(audit, evidence['evolver_guid'], 'pigman', 12, 'evolved', 'forest_foreman')
    elif name.startswith('26_'):
        assert len(pets) == 5 and any(p['gear_attached'] for p in audit['pets'])
        assert any(p['shiny'] for p in audit['pets']) and any(p['everstone'] and p['scale'] == .72 for p in audit['pets'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dest', type=Path, default=Path('/srv/pal-craft-preview/game-review'))
    parser.add_argument('--prune', action='store_true',
                        help='rebuild from a clean staging directory (also the default)')
    parser.add_argument('--motion-source', type=Path, help='validated replacement captures, staged before atomic publication')
    parser.add_argument('--pilot-source', type=Path, help='Beefalo contract and detail WebP boards, optional contract MP4')
    parser.add_argument('--outfit-source',type=Path,help='Compiled pig, bee and hound comparison boards')
    parser.add_argument('--pigman-source', type=Path, help='Pigman native-preview output directory with native.json')
    args = parser.parse_args()

    if args.pigman_source and not args.prune:
        parser.error('--pigman-source requires --prune')
    if args.pigman_source and not (args.motion_source or args.pilot_source or args.outfit_source):
        publish_pigman(args.pigman_source,args.dest)
        return

    from game_review_portal import publish
    publish(args.dest, args.motion_source, args.pilot_source, args.outfit_source,args.pigman_source)


if __name__ == '__main__':
    main()
