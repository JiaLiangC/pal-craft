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
    assert pet['build'] == pet['skin'] == pet['render_build'] == skin, pet


def validate_axe(proof, *, foreman, complete):
    build = 'pc_pigman_forest_foreman_skin' if foreman else 'pc_pigman_skin'
    core = 'pc_pigman_foreman_chop' if foreman else 'pc_pigman_chop'
    actor, tree = proof.get('axe_actor'), proof.get('axe_target')
    hits, stages = proof.get('axe', []), proof.get('strokes', [])
    if not actor or not tree or not hits or len(hits) != len(proof['strikes']):
        raise ValueError('Missing real axe target or stroke observations')
    for hit in hits:
        if (hit.get('target'), hit.get('clip'), hit.get('frame'), hit.get('facings')) != (tree, core, 15, 2):
            raise ValueError(f'Wrong axe contact: {hit}')
    sequence = [('prepare', 'idle_loop', 4), ('core', core, 2), ('recover', 'idle_loop', 4)]
    if len(stages) < 2 or complete and len(stages) != len(hits)*3:
        raise ValueError(f'Incomplete axe transitions: {stages}')
    for i, stage in enumerate(stages):
        if (stage.get('phase'), stage.get('clip'), stage.get('facings')) != sequence[i % 3]:
            raise ValueError(f'Wrong axe transition: {stage}')
    for row in hits + stages:
        if (row.get('id') != actor or row.get('level') != 'L2' or row.get('source') != 'insert'
                or row.get('painted') is not False
                or (row.get('bank'), row.get('build'), row.get('skin')) != ('pigman', build, build)):
            raise ValueError(f'Wrong axe identity: {row}')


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
        assert evidence['initial_work'] > 1 and evidence['strikes'] and set(evidence['strikes']) == {15}
        assert not evidence.get("desync") and evidence['contacts']['chop'] == len(evidence['strikes'])
        validate_axe(evidence, foreman=True, complete=False)
        poses = {'prepare': ('idle_loop', 4), 'core': ('pc_pigman_foreman_chop', 2), 'recover': ('idle_loop', 4)}
        assert any(p['guid'] == evidence['axe_actor'] and p.get('job') == p.get('logical') == 'chop'
                   and p['state'] == 'work' and p['form'] == 'forest_foreman'
                   and p['render_build'] == p['skin'] == 'pc_pigman_forest_foreman_skin'
                   and p.get('phase') in poses and (p['animation'], p['facings']) == poses[p['phase']]
                   for p in pets)
    elif name.startswith('19_'):
        assert evidence.get('loaded') == 12 and any(p.get('cargo') == 'log' and p['state'] in ('walk','run')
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
    args = parser.parse_args()

    from game_review_portal import publish
    publish(args.dest, args.motion_source)


if __name__ == '__main__':
    main()
