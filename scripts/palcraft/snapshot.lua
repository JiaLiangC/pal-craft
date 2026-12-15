local M = {}
local copy = require("palcraft/logistics").Copy
local species = require("palcraft/species")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local gear = require("palcraft/pal_gear")
function M.Pal(data, inst, player)
    local stats = growth.GetStats(inst or data)
    local row = { id = data.id, species_id = data.species, name = data.nickname, nature = data.nature,
        level = data.level, stage = data.stage, form = data.form, shiny = data.shiny, everstone = data.everstone,
        attribute = stats.element, faction = stats.faction, health = data.health * stats.health, maxhealth = stats.health,
        hunger = data.hunger, mood = data.mood, bond = data.bond, xp = data.xp,
        xp_next = growth.XpThresholds[math.min(20, data.level + 1)], skills = copy(data.skills),
        learned_skills = copy(data.learned_skills), abilities = copy(data.abilities), gear = data.gear,
        medals = copy(data.medals), active = inst ~= nil, record = copy(data),
        skill_choices = {}, gear_choices = {}, evolution_choices = {}, ascension_choices = {} }
    if not inst then return row end
    local worker, g = inst.components.pal_worker, inst.components.pal_genetics
    row.following, row.status, row.plan, row.last_plan = worker.followonly, worker.status_text, copy(worker.plan), copy(worker.last_plan)
    row.stationed = worker.base ~= nil and not worker.followonly
    row.roles = {}
    for role in pairs(inst.pal_species.skills) do row.roles[#row.roles + 1] = role end
    table.sort(row.roles)
    for _, id in ipairs(g.learned_skills) do if skills.Compatible(inst, id) then row.skill_choices[#row.skill_choices + 1] = { id = id } end end
    if not player then return row end
    for _, slots in ipairs({ player.components.inventory.itemslots, { player.components.inventory:GetActiveItem() },
        player.components.inventory:GetOverflowContainer() and player.components.inventory:GetOverflowContainer().slots or {} }) do
        for _, item in pairs(slots) do
            if gear.Gear[item.prefab] then
                local ok, why = gear.IsUnlocked(item.prefab, gear.ProgressFor(player))
                row.gear_choices[#row.gear_choices + 1] = { id = item.prefab, guid = item.GUID, reason = not ok and tostring(why) or nil }
            end
            local book = skills.Books[item.prefab] or item._pal_skill_book and skills.Books["pc_skillbook_" .. item._pal_skill_book.skill_id]
            if book and skills.Compatible(inst, book.skill) then
                local ok = gear.Meets(gear.ProgressFor(player), book.bosses_all, book.bosses_any)
                row.skill_choices[#row.skill_choices + 1] = { id = book.skill, book_guid = item.GUID, reason = not ok and "需先击败对应 Boss" or nil }
            end
        end
    end
    local ctx = growth.Context(inst)
    ctx.inventory = player.components.inventory
    for _, f in ipairs(inst.pal_species.forms) do
        ctx.form_id = f.id
        local ok, why = growth.CanEvolve(inst, ctx)
        row.evolution_choices[#row.evolution_choices + 1] = { id = f.id, name = f.name, reason = not ok and tostring(why) or nil }
        row.can_evolve = row.can_evolve or ok
    end
    for _, faction in ipairs({ "shadow", "lunar" }) do
        local ok, why = growth.CanAscend(inst, faction, ctx)
        row.ascension_choices[#row.ascension_choices + 1] = { id = faction, name = faction == "shadow" and "暗影升华" or "月亮升华", reason = not ok and tostring(why) or nil }
        row.can_ascend = row.can_ascend or ok
    end
    row.evolve_reason = not row.can_evolve and "需要 Lv.12 与对应条件" or nil
    row.ascend_reason = not row.can_ascend and "需要已进化、终局首杀与材料" or nil
    return row
end
function M.Camp(snapshot, base, player)
    local logistics = require("palcraft/logistics")
    local world = require("palcraft/pal_world_loop")
    snapshot.areas, snapshot.warehouses, snapshot.wanderers = snapshot.routes, {}, {}
    snapshot.worker_limit, snapshot.follower_limit = snapshot.workers_limit, snapshot.followers_limit
    snapshot.workers = require("palcraft/registry").CountStationed(nil, base.inst)
    snapshot.followers = require("palcraft/registry").CountFollowing(player.userid)
    snapshot.encyclopedia = copy(TheWorld.components.pal_society.species_seen[player.userid] or {})
    for id, value in pairs(snapshot.encyclopedia) do if type(value) ~= "table" then snapshot.encyclopedia[id] = {} end end
    local bosses = snapshot.bosses
    snapshot.bosses = {}
    for _, boss in ipairs(bosses) do
        boss.cleared = boss.personal ~= nil
        boss.contributors = boss.personal and boss.personal.heroes or {}
        snapshot.bosses[boss.id] = boss
    end
    for _, entry in ipairs(snapshot.pals) do
        local pet = require("palcraft/registry").Pal(entry.id)
        local row = M.Pal(entry.record, pet, player)
        for key, value in pairs(row) do entry[key] = value end
    end
    for _, box in ipairs(logistics.Warehouses(base)) do
        local row, storage = logistics.DescribeBox(base, box), box.components.pal_storage_owner
        row.guid, row.authorized, row.can_edit = box.GUID, storage.auto, storage.owner == player.userid
        row.minimum, row.maximum, row.samples, row.sample_choices = storage.reserve, storage.limit, {}, {}
        for id in pairs(base.storage_samples and base.storage_samples[storage.id] or {}) do row.samples[#row.samples + 1] = id end
        for _, item in pairs(box.components.container.slots) do
            row.item = row.item or item.prefab
            row.sample_choices[#row.sample_choices + 1] = { id = item.prefab, name = item.prefab }
        end
        snapshot.warehouses[#snapshot.warehouses + 1] = row
    end
    local district_ids = { golden_forestry = "golden_forest", rehab_courtyard = "recovery_court", hearth_forge = "hearth_workshop" }
    local districts = snapshot.districts
    snapshot.districts = {}
    for _, row in ipairs(districts.districts or districts) do snapshot.districts[district_ids[row.id] or row.id] = row end
    snapshot.district_links, snapshot.district_discovered = {}, {}
    for _, row in ipairs(districts.districts or {}) do if row.discovered then snapshot.district_discovered[district_ids[row.id] or row.id] = true end end
    for _, link in ipairs(districts.links or {}) do
        local from, to = Ents[link.from], Ents[link.to]
        if from and to then
            local a, b = from:GetPosition(), to:GetPosition()
            snapshot.district_links[#snapshot.district_links + 1] = { source = { x = a.x, z = a.z }, target = { x = b.x, z = b.z },
                kind = link.kind == "synergy" and "bonus" or link.kind == "hint" and "hidden" or link.kind, text = link.label }
        end
    end
    snapshot.stock = copy(snapshot.season_supply)
    snapshot.food_days = snapshot.season_supply.days or "样本不足"
    snapshot.stock.can_edit, snapshot.stock.presets = true, {}
    for _, row in ipairs(snapshot.stock.items or {}) do row.count, row.name, row.shortage = row.available, row.prefab, row.gap > 0 end
    for _, preset in ipairs({ "pioneer", "winter", "expedition" }) do
        local preview = logistics.SeasonSupply(base, preset, 5)
        preview.available = true
        for _, row in ipairs(preview.items) do row.name, row.minimum, row.maximum = row.prefab, row.available, row.available + row.gap end
        snapshot.stock.presets[preset] = preview
    end
    snapshot.tribute.used = snapshot.tribute.week.count
    snapshot.tribute.crates, snapshot.tribute.carriers = {}, {}
    for id, def in pairs(snapshot.tribute.categories) do
        def.used = snapshot.tribute.week.categories[id] == true
        def.available = not def.used and snapshot.tribute.used < 3 and base.level >= 2
        def.cost_text = require("palcraft/balance").CostText(def.cost)
    end
    local s = TheWorld.components.pal_society
    for id, crate in pairs(s and s.tribute_crates or {}) do
        if crate.owner == player.userid then snapshot.tribute.crates[#snapshot.tribute.crates + 1] = { id = id, name = world.TributeCategories[crate.category].name } end
    end
    for _, pal in ipairs(snapshot.pals) do
        if pal.species_id == "beefalo" then snapshot.tribute.carriers[#snapshot.tribute.carriers + 1] = { id = pal.id, name = pal.name } end
    end
    for _, entry in ipairs(snapshot.strays) do
        local row = copy(entry)
        row.name, row.species_id, row.days_left = species.Get(entry.species).name, entry.species, math.max(0, entry.expires - TheWorld.state.cycles)
        row.can_visit, row.can_adopt = true, true
        snapshot.wanderers[#snapshot.wanderers + 1] = row
    end
    for _, entity in pairs(Ents or {}) do
        local archive = entity.components and entity.components.pal_archive
        if archive and archive:CanUse(player) and entity:GetDistanceSqToInst(base.inst) <= base.radius ^ 2 then
            snapshot.archive = archive:Snapshot(player)
            player._pc_archive_open = entity
            break
        end
    end
    snapshot.vein = snapshot.veins[1]
    if snapshot.vein then snapshot.vein.id, snapshot.vein.available = tostring(snapshot.vein.guid), snapshot.vein.durability < 100 end
    local nursery = snapshot.nurseries[1]
    snapshot.nursery = { locked = nursery and nursery.remaining ~= nil, parents = {}, id = nursery and nursery.id }
    if nursery then
        snapshot.facility_id = nursery.id
        local container = Ents[nursery.guid].components.container
        for slot = 1, 2 do
            local entity = container:GetItemInSlot(slot)
            local capture = entity and entity.components.pal_capture
            local data = capture and capture.record
            if data and base:IsMember(data.owner) then
                snapshot.nursery.parents[#snapshot.nursery.parents + 1] = { id = data.id, name = data.nickname, abilities = copy(data.abilities) }
            end
        end
        snapshot.nursery.has_rainbow = container:GetItemInSlot(4) and container:GetItemInSlot(4).prefab == "opalpreciousgem"
        snapshot.nursery.reason = nursery.reason
        snapshot.nursery.preview = nursery.reason or "双亲与材料使用孵化巢原版容器栏；高级档双亲各选一特性。"
    end
    snapshot.relays = {}
    for _, area in ipairs(snapshot.routes) do
        for _, source in ipairs(area.sources or {}) do
            for _, pal in ipairs(snapshot.pals) do
                if pal.species_id == "beefalo" then snapshot.relays[#snapshot.relays + 1] = {
                    name = source.name, box_id = source.id, carrier_id = pal.id, carrier_name = pal.name, area_id = area.id } end
            end
        end
    end
    snapshot.offscreen = { days = snapshot.offscreen_summary and snapshot.offscreen_summary.days or 0, items = {} }
    for id, count in pairs(snapshot.offscreen_summary and snapshot.offscreen_summary.received or {}) do
        snapshot.offscreen.items[#snapshot.offscreen.items + 1] = { name = id, count = count }
    end
    return snapshot
end
return M
