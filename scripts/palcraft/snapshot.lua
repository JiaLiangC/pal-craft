local M = {}
local S = require("palcraft/strings")
local copy = require("palcraft/logistics").Copy
local species = require("palcraft/species")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local gear = require("palcraft/pal_gear")
function M.Mentor(inst, player)
    local worker = inst.components.pal_worker
    local base = worker and worker.base and worker.base.components.pal_base_terminal
    local g, society = inst.components.pal_genetics, TheWorld.components.pal_society
    local registered = society and society.mentors[g.id]
    local result = { can_teach = g.growth.level == 20, shared = registered and registered.shared == true or false,
        can_share = g.growth.level == 20 and inst.components.pal_companion.owner == player.userid and base ~= nil,
        available = false, choices = {}, borrowed = {}, progress = 0, total = 3 }
    if not base then result.reason = "请让师徒驻守同一营地" return result end
    local function add(teacher, pupil)
        local tg, pg = teacher.components.pal_genetics, pupil.components.pal_genetics
        local authorized = society.mentors[tg.id]
        if tg.growth.level ~= 20 or pg.growth.level >= 20 or pupil.components.pal_companion.owner ~= player.userid
            or teacher == pupil or teacher.components.pal_worker.base ~= worker.base or pupil.components.pal_worker.base ~= worker.base
            or teacher.components.health:IsDead() or pupil.components.health:IsDead()
            or not skills.CanDemonstrate(teacher, pupil)
            or teacher.components.pal_companion.owner ~= player.userid and not (authorized and authorized.shared and not authorized.paused
                and authorized.owner == teacher.components.pal_companion.owner and authorized.base == base.id and base:IsMember(authorized.owner)) then return end
        for _, id in ipairs(tg.learned_skills) do
            local lesson = society.lessons[pg.id] and society.lessons[pg.id][id]
            local pending = lesson and lesson.mentor == tg.id and not lesson.complete
            local allowed, why = skills.CanLearn(pupil, id)
            if skills.Compatible(teacher, id) and (allowed or pending and why == "KNOWN") then
                local progress = lesson and lesson.mentor == tg.id and lesson.count or 0
                local row = { teacher_id = tg.id, teacher_name = tg.nickname, pupil_id = pg.id, pupil_name = pg.nickname,
                    skill_id = id, progress = progress, shared = teacher.components.pal_companion.owner ~= player.userid }
                result.choices[#result.choices + 1] = row
                if row.shared then result.borrowed[#result.borrowed + 1] = copy(row) end
                result.progress = math.max(result.progress, progress)
            end
        end
    end
    if result.can_teach then
        for pupil in pairs(base.workers) do if pupil:IsValid() then add(inst, pupil) end end
    else
        for teacher in pairs(base.workers) do if teacher:IsValid() then add(teacher, inst) end end
    end
    result.available = #result.choices > 0
    result.reason = not result.available and "需要同营 Lv.20 师傅、本人徒弟与尚未学会的同工种技能" or nil
    return result
end
local function branch(id, name, form, ok, why, ctx, stats)
    local cost, missing = {}, {}
    local function material(item, n)
        local label = S.ItemName(item) .. "x" .. n
        cost[#cost+1] = label
        if not (ctx.inventory and ctx.inventory:Has(item, n)) then missing[#missing+1] = label end
    end
    for item, count in pairs(form.materials or {}) do material(item, count) end
    table.sort(cost)
    table.sort(missing)
    if form.catalyst_any then
        local options = {}
        for _, item in ipairs(form.catalyst_any) do options[#options+1] = S.ItemName(item) end
        cost[#cost+1] = (form.condition_any and "救援或" or "") .. table.concat(options, "或")
    end
    local requirements = {LEVEL="升到 Lv.12", EVOLVED="已经进化", BOND="亲密达到 "..(form.bond or 0),
        FULLMOON="等待满月", THUNDERSTORM="等待雷暴", EVOLVE_FIRST="先完成进化",
        AFFINITY_UNCHANGED="已是该阵营", RESCUE_OR_CATALYST="救援一次或带催化物",
        PACK_FULL="请先清空超出的驮包栏位", BUSY="临时防卫结束后再进化",
        BOSS=form.faction == "shadow" and "先击败远古织影者" or "先击败天体英雄",
        MATERIALS="缺 "..table.concat(#missing > 0 and missing or cost,"、")}
    local target = form.role or stats.role
    local change = target and ((require("palcraft/career_data").RoleNames[target] or S.Roles[target] or target)) or ""
    return { id=id, name=name, cost_text=#cost > 0 and table.concat(cost, "、") or "无需材料",
        role=change, reason=not ok and (requirements[why] or "暂不满足条件") or nil }
end

-- One physical choice per type. Prefer carried items, then warehouses in
-- terminal-distance order. No full inventory or stock records go over RPC.
local function gearChoices(player, base)
    local items, logistics = require("palcraft/items"), require("palcraft/logistics")
    local choices, seen, progress = {}, {}, gear.ProgressFor(player)
    local function add(item, location, box_id)
        local id = item.prefab
        if not gear.Gear[id] or seen[id] then return end
        local ok, why = gear.IsUnlocked(id, progress)
        local reason = not ok and ("先击败" .. (S.Bosses[why] and S.Bosses[why].name or "对应首领")) or nil
        choices[#choices + 1] = { id = id, guid = item.GUID, location = location, box_id = box_id, reason = reason }
        seen[id] = true
    end
    items.Visit(player.components.inventory, function(item)
        if gear.Gear[item.prefab] and item.components.inventoryitem
            and item.components.inventoryitem:GetGrandOwner() == player then add(item, "背包") end
    end)
    if base and logistics.CanManage(base, player) then
        local places = require("palcraft/place_names")
        local bond = require("components/pal_bond")
        for _, box in ipairs(logistics.Warehouses(base)) do
            if bond.AllowsGearBox(player, base, box) then
                local checked = {}
                items.Visit(box.components.container, function(item)
                    local id = item.prefab
                    if gear.Gear[id] and not seen[id] and not checked[id]
                        and logistics.CanWithdrawItem(box,item) then
                        checked[id] = true
                        if logistics.Available(base, box, id) > 0 then
                            add(item, places.Name(box.components.pal_storage_owner), logistics.ID(box))
                        end
                    end
                end, false)
            end
        end
    end
    return choices
end

function M.Pal(data, inst, player, base, gear_cache)
    local stats = growth.GetStats(inst or data)
    local aptitude = require("palcraft/aptitude").Profile(inst or data)
    local talent = require("palcraft/talents").Get(data.species)
    local g = inst and inst.components.pal_genetics or data
    local row = { id = data.id, species_id = data.species, name = data.nickname, nature = data.nature,
        level = data.level, stage = data.stage, form = data.form, shiny = data.shiny, everstone = data.everstone,
        attribute = stats.element, faction = stats.faction, rift_affinity = data.rift_affinity,
        ascended_from = data.career and data.career.ascended_from,
        tusk = data.career and data.career.tusk,
        health = data.health * stats.health, maxhealth = stats.health,
        role = stats.role, work_percent = math.floor(stats.work*100+.5),
        attack = math.floor(stats.damage+.5), cargo = stats.cargo, pack = stats.pack,
        hunger = data.hunger, mood = data.mood, bond = data.bond, xp = data.xp,
        xp_next = growth.XpThresholds[math.min(20, data.level + 1)], skills = copy(g.skills),
        preset = skills.ActivePreset(inst or data), defending = skills.IsDefending(inst or data) or nil,
        aptitude = { production = aptitude.production, combat = aptitude.combat, support = aptitude.support },
        talent = { id = talent.id, name = talent.name },
        abilities = copy(data.abilities), gear = data.gear, medals = copy(data.medals), active = inst ~= nil,
        skill_choices = {}, gear_choices = {}, evolution_choices = {}, ascension_choices = {} }
    if data.career and data.career.garden then row.garden_names = require("palcraft/flowers").Names(data.career.garden) end
    if not inst then return row end
    local worker = inst.components.pal_worker
    if data.species == "beefalo" then row.cargo_count = worker:CargoCount() end
    row.following, row.status, row.plan, row.last_plan = worker.followonly, worker.status_text, copy(worker.plan), copy(worker.last_plan)
    row.state = worker.status
    row.stationed = worker.base ~= nil and not worker.followonly
    row.guard = require("palcraft/defense").Assigned(worker)
    row.guard_post = worker.guard_anchor and worker.guard_anchor:IsValid() and worker.guard_anchor.GUID or nil
    row.can_guard = inst.pal_species.can_fight and worker:Level("guard")>0
    row.roles, row.work_preferences = {}, {}
    local work=require("palcraft/work_plan")
    for role in pairs(inst.pal_species.skills) do
        if work.IsWorkRole(role) then
            row.roles[#row.roles+1]=role
            row.work_preferences[role] = require("palcraft/work_preferences").Get(worker, role)
        end
    end
    table.sort(row.roles)
    local seen = {}
    for _, id in ipairs(g.learned_skills) do
        seen[id] = true
        row.skill_choices[#row.skill_choices + 1] = { id = id, reason = skills.LockReason(inst, id) }
    end
    if not player then return row end
    if data.species == "hound" then row.training = require("palcraft/pack_training").Preview(inst,player) end
    if not inst.components.pal_bond:CanManage(player, base) then
        row.edit_blocked = data.owner ~= player.userid and "仅主人可改配" or "靠近伙伴或到驻守营地再改配"
    else
        row.gear_choices = gear_cache and gear_cache.choices or gearChoices(player, base)
        if gear_cache then gear_cache.choices = row.gear_choices end
    end
    row.mentor = M.Mentor(inst, player)
    for _, slots in ipairs({ player.components.inventory.itemslots, { player.components.inventory:GetActiveItem() },
        player.components.inventory:GetOverflowContainer() and player.components.inventory:GetOverflowContainer().slots or {} }) do
        for _, item in pairs(slots) do
            local book = skills.ItemBook(item)
            if book and not seen[book.skill] and skills.Compatible(inst, book.skill) then
                seen[book.skill] = true
                local ok, why = skills.CanRead(inst, item)
                local reason = why == "ANCIENT" and "先探索远古遗迹" or "先击败" .. (S.Bosses[why] and S.Bosses[why].name or "对应首领")
                row.skill_choices[#row.skill_choices + 1] = { id = book.skill, book_guid = item.GUID, reason = not ok and reason or nil }
            end
        end
    end
    local ctx = growth.Context(inst)
    ctx.inventory = player.components.inventory
    for _, f in ipairs(inst.pal_species.forms) do
        ctx.form_id = f.id
        local ok, why = growth.CanEvolve(inst, ctx)
        row.evolution_choices[#row.evolution_choices + 1] = branch(f.id, f.name, f, ok, why, ctx, stats)
        row.can_evolve = row.can_evolve or ok
    end
    for _, faction in ipairs({ "shadow", "lunar" }) do
        local ok, why = growth.CanAscend(inst, faction, ctx)
        row.ascension_choices[#row.ascension_choices + 1] = branch(faction, faction == "shadow" and "暗影升华" or "月亮升华",
            {faction=faction, materials=growth.AscensionCost(inst, faction)}, ok, why, ctx, stats)
        row.can_ascend = row.can_ascend or ok
    end
    row.evolve_reason = not row.can_evolve and (row.evolution_choices[1] or {}).reason or nil
    row.ascend_reason = not row.can_ascend and row.ascension_choices[1].reason or nil
    return row
end
local function campNotice(camp)
    local defense = camp.defense or {}
    if defense.active then
        return {text=defense.alert or "营地受到威胁，请核对守卫排班", page="defense", label="查看防线"}
    end
    if camp.priority_notice then return camp.priority_notice end
    local visitor = camp.wanderers[1]
    if visitor then return {text=visitor.name.." 来访 · 剩余 "..visitor.days_left.." 天", page="wanderers", label="接待访客"} end
    local blocked
    for _, pal in ipairs(camp.pals) do
        if pal.owned and pal.active and not pal.downed then
            local plan, name = pal.plan or {}, pal.name or "伙伴"
            if plan.area and plan.area ~= "" and plan.role ~= "haul" and not pal.order_reason then
                for _, area in ipairs(camp.routes) do
                    if area.id == plan.area and area.bound and area.source and not area.has_hauler then
                        for _, relay in ipairs(camp.relays) do
                            if relay.area_id == area.id and relay.box_id == area.source and not relay.reason then
                                return {text=name.." · "..area.name.." 中转缺人", label="安排运输", page="jobs",
                                    pal_id=pal.id, step=4, area_id=area.id, role=plan.role, box_id=area.source}
                            end
                        end
                    end
                end
            end
            if pal.state == "blocked" and not blocked then
                local text = name.." · "..(pal.status or "工作受阻")
                if pal.action == "warehouse" then
                    blocked = {text=text, label="查看仓库", page="warehouse", box_id=plan.destination}
                elseif pal.action == "facilities" or pal.action == "feeder" then
                    blocked = {text=text, label="查看设施", page="facilities"}
                elseif not pal.order_reason then
                    blocked = {text=text, label="调整派工", page="jobs", pal_id=pal.id, role=plan.role,
                        step=plan.role and 3 or 2}
                end
            end
        end
    end
    if blocked then return blocked end
    if defense.shortage then
        return {text="上次守营后，"..S.ItemName(defense.shortage).."可取余量不足，建议核对补库。",
            page="defense",label="查看守营"}
    end
    if camp.stock and camp.stock.urgent then
        return {text=S.ItemName(camp.stock.urgent).." · 备货不足", page="warehouse", label="查看备货"}
    end
    if (camp.upgrade and camp.upgrade.available) or (camp.industry_upgrade and camp.industry_upgrade.available) then
        return {text="监工台已满足升级条件", page="upgrade", label="查看升级"}
    end
end

function M.Camp(snapshot, base, player)
    local logistics = require("palcraft/logistics")
    local world = require("palcraft/pal_world_loop")
    local work = require("palcraft/work_plan")
    local registry = require("palcraft/registry")
    snapshot.areas, snapshot.warehouses, snapshot.wanderers = snapshot.routes, {}, {}
    snapshot.worker_limit, snapshot.follower_limit = snapshot.workers_limit, snapshot.followers_limit
    snapshot.workers = require("palcraft/registry").CountStationed(nil, base.inst)
    snapshot.followers = require("palcraft/registry").CountFollowing(player.userid)
    snapshot.encyclopedia = copy(TheWorld.components.pal_society.species_seen[player.userid] or {})
    for id, value in pairs(snapshot.encyclopedia) do if type(value) ~= "table" then snapshot.encyclopedia[id] = {} end end
    for id, page in pairs((TheWorld.components.pal_society.collection or {})[player.userid] or {}) do
        snapshot.encyclopedia[id] = copy(page)
    end
    local bosses = snapshot.bosses
    snapshot.bosses = {}
    for _, boss in ipairs(bosses) do
        boss.cleared = boss.personal ~= nil
        boss.contributors = require("palcraft/boss_progress").Heroes(boss.personal and boss.personal.heroes)
        snapshot.bosses[boss.id] = boss
    end
    local gear_cache = {}
    for _, entry in ipairs(snapshot.pals) do
        local pet = require("palcraft/registry").Pal(entry.id)
        local row = M.Pal(entry.record, pet, player, base, gear_cache)
        row.order_reason = work.OrderReason(base,player,pet)
        row.fighting = pet and (pet._pal_defense or pet.components.combat and pet.components.combat.target)
            and true or nil
        row.can_haul = pet and pet.pal_species.id == "beefalo" and pet.components.pal_worker:Level("haul") > 0 or nil
        if pet and not row.order_reason then
            local reasons = { auto=work.RoleReason(pet,"auto") }
            for _, role in ipairs(row.roles) do reasons[role] = work.RoleReason(pet,role) end
            if next(reasons) then row.role_reasons = reasons end
        end
        if not pet or pet.components.pal_worker.base ~= base.inst then
            row.guard, row.guard_post, row.stationed = false, nil, false
        end
        for key, value in pairs(row) do entry[key] = value end
    end
    for _, entry in ipairs(snapshot.revival or {}) do
        local row = M.Pal(entry.record)
        row.downed, row.health, row.owned = true, 0, true
        row.revival = { base_id = base.id, state = entry.state, remaining = entry.remaining, seconds = entry.seconds, cost = copy(entry.cost),
            cost_text = require("palcraft/balance").CostText(entry.cost), can_claim = entry.can_claim, claim_reason = entry.claim_reason }
        row.status = "倒下 · " .. (entry.state == "lost" and "等待开始复活" or entry.state == "healing" and "恢复中" or "可领回原球")
        if not snapshot.priority_notice then snapshot.priority_notice = {
            text = row.name .. " · " .. row.status, page = "pals", pal_id = row.id } end
        snapshot.pals[#snapshot.pals + 1] = row
    end
    snapshot.defense = require("palcraft/defense").Snapshot(base)
    snapshot.order_revision = base.production_ledger and base.production_ledger.revision
    local supply = require("palcraft/battle_supply")
    for _, box in ipairs(logistics.Warehouses(base)) do
        local row, storage = logistics.DescribeBox(base, box), box.components.pal_storage_owner
        row.guid, row.authorized, row.can_edit = box.GUID, storage.auto, storage.owner == player.userid
        row.battle = supply.Snapshot(base,box)
        row.battle_stock={}
        for _,item in ipairs({"honey","silk","ice"}) do
            row.battle_stock[item]={available=logistics.Unreserved(base,box,item),reserved=supply.Reserved(base,box,item)}
        end
        row.minimum, row.maximum, row.samples, row.sample_choices = storage.reserve, storage.limit, {}, {}
        for id in pairs(base.storage_samples and base.storage_samples[storage.id] or {}) do row.samples[#row.samples + 1] = id end
        for _, item in pairs(box.components.container.slots) do
            row.item = row.item or item.prefab
            row.sample_choices[#row.sample_choices + 1] = { id = item.prefab, name = S.ItemName(item.prefab) }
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
    for _, row in ipairs(snapshot.stock.items or {}) do
        row.label = S.ItemName(row.prefab)
        row.count, row.name, row.shortage = row.available, row.label, row.gap > 0
    end
    for _, preset in ipairs({ "pioneer", "winter", "expedition" }) do
        local preview = preset == snapshot.stock.preset and copy(snapshot.season_supply) or logistics.SeasonSupply(base,preset,base.supply_days or 5)
        preview.available = true
        for _, row in ipairs(preview.items) do
            row.label = S.ItemName(row.prefab)
            row.name, row.goals = row.label, logistics.SupplyGoals(row,preset)
            if row.prefab=="meatballs" and row.expiring>0 then
                row.freshGaps = {}
                for days,target in pairs(row.goals) do
                    row.freshGaps[days] = logistics.FreshMealGap(target,row.available,row.expiring)
                end
            end
        end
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
        local meal = world.FindMeal(player)
        row.meal_guid, row.meal_name = meal and meal.GUID, meal and S.ItemName(meal.prefab)
        row.can_adopt = entry.wish_met == true or meal ~= nil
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
        snapshot.nursery.remaining = nursery.remaining
        snapshot.nursery.progress = nursery.remaining and math.max(0, math.min(99,
            math.floor(100 * (1 - nursery.remaining / (nursery.duration or 480))))) or nil
        snapshot.facility_id = nursery.id
        local container = Ents[nursery.guid].components.container
        local nest = snapshot.nursery
        local ingredient = container:GetItemInSlot(3)
        nest.advanced = ingredient ~= nil and ingredient.prefab == "royal_jelly"
        nest.ready, nest.plan = nursery.ready, nursery.plan
        for slot = 1, 2 do
            local entity = container:GetItemInSlot(slot)
            local capture = entity and entity.components.pal_capture
            local data = capture and capture.record
            if data and base:IsMember(data.owner) then
                nest.parents[#nest.parents + 1] = { id = data.id, slot=slot, name = data.nickname, abilities = copy(data.abilities),
                    species_id=data.species, level=data.level, shiny=data.shiny, form=data.form, stage=data.stage,
                    owner=data.owner, owned=data.owner==player.userid }
            end
        end
        snapshot.nursery.has_rainbow = container:GetItemInSlot(4) and container:GetItemInSlot(4).prefab == "opalpreciousgem"
        local a, b = nest.parents[1], nest.parents[2]
        if a and b then
            nest.shared = a.owner ~= b.owner
            nest.guaranteed = (nursery.misses or 0) >= 9
            for i,parent in ipairs(nest.parents) do
                parent.selected = nursery["trait"..i]
                parent.approved = nursery["approved"..i] and nursery.recipient == a.owner
            end
            local family = species.Get(a.species_id).family
            local extra = family == "bird" and "高脚鸟蛋" or family == "lavae" and "龙蝇蛋" or nest.has_rainbow and "彩虹宝石"
            nest.cost = (nest.advanced and "蜂王浆x1" or "蜂蜜x3") .. (extra and " + "..extra or "")
        end
        snapshot.nursery.reason = nursery.reason
        snapshot.nursery.preview = nursery.remaining and ("孵化中 · " .. snapshot.nursery.progress .. "% · 剩余 "
            .. math.ceil(nursery.remaining) .. " 秒 · 双亲与幼崽已锁定")
            or nursery.reason or "双亲与材料使用孵化巢原版容器栏；高级档双亲各选一特性。"
    end
    snapshot.relays = {}
    for _, area in ipairs(snapshot.routes) do
        local post = registry.Station(area.id)
        local zone = post and post.components.pal_workplace
        if not area.bound then area.reason = "木牌未绑定到本营地"
        elseif area.destination and not logistics.Find(base,area.destination) then area.reason = "收货仓失效，请先重选" end
        local carriers = {}
        for _, id in ipairs(area.haulers or {}) do
            local carrier = registry.Pal(id)
            if carrier and base.workers[carrier] and not carrier.components.pal_worker.returning
                and require("palcraft/outpost").CanHaul(base,carrier,zone) then
                area.has_hauler = true
                if carrier.pal_species.id == "beefalo" and carrier.components.pal_companion.owner == player.userid then
                    carriers[#carriers+1] = { id=id, name=carrier.components.pal_career:Name() }
                end
            end
        end
        for _, source in ipairs(area.sources or {}) do
            local reason = area.reason or work.SourceReason(base,player,zone,source)
            for _, carrier in ipairs(carriers) do
                snapshot.relays[#snapshot.relays + 1] = { name=source.name, box_id=source.id,
                    carrier_id=carrier.id, carrier_name=carrier.name, area_id=area.id, reason=reason }
            end
            if #carriers == 0 then
                snapshot.relays[#snapshot.relays+1] = { name=source.name, box_id=source.id, area_id=area.id,
                    reason=reason }
            end
        end
    end
    snapshot.priority_notice = campNotice(snapshot)
    local last = snapshot.offscreen_summary
    local report = { days = last and last.days, items = {} }
    snapshot.offscreen = report
    if last then
        report.status = last.committed and "已核对入库" or "本批未入账"
        if last.reason and last.reason ~= "nil" then
            -- Never expose a server traceback or save path as a warehouse hint.
            report.blocked = last.reason:find("%.lua:") and "交接未完成，请核对仓库和工作区" or last.reason
        end
        for id, count in pairs(last.received or {}) do
            if last.committed and count > 0 then
                report.items[#report.items + 1] = { name = S.ItemName(id), count = count, prefab = id }
            end
        end
        table.sort(report.items, function(a,b) return a.prefab < b.prefab end)
    end
    return snapshot
end
return M
