local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local access = require("palcraft/access")
local M = {}
local function society() return TheWorld and TheWorld.components and TheWorld.components.pal_society end
local function day() return TheWorld.state.cycles or 0 end
local function validid(id) return type(id) == "string" and #id > 0 and #id <= 128 end
local function companion(pal) return pal and pal:IsValid() and pal.components.pal_companion end
local function record(pal) local c = companion(pal) return c and c:GetRecord() end
local function alive(pal) return companion(pal) and pal.components.health and not pal.components.health:IsDead() end
local function playerFor(id)
    for _, player in ipairs(AllPlayers or {}) do if player.userid == id and player:IsValid() then return player end end
end

M.Bosses = {
    { id = "deerclops", prefab = "deerclops", tier = 1, name = "独眼巨鹿", medal = "破冬巨鹿", core = "winter", book = "ice_shatter" },
    { id = "moose", prefab = "moose", tier = 1, name = "鹿鸭", medal = "驭雷鹿鸭", core = "spring", book = "thunder_descent" },
    { id = "antlion", prefab = "antlion", tier = 1, name = "蚁狮", medal = "平沙蚁狮", core = "summer", book = "thorn_aura" },
    { id = "bearger", prefab = "bearger", tier = 1, name = "熊獾", medal = "御秋熊獾", core = "autumn", book = "combo_slam" },
    { id = "dragonfly", prefab = "dragonfly", tier = 2, name = "龙蝇", medal = "屠龙勇士", book = "firestorm" },
    { id = "beequeen", prefab = "beequeen", tier = 2, name = "蜂王", medal = "御蜂先锋", book = "life_bloom" },
    { id = "klaus", prefab = "klaus", tier = 2, name = "克劳斯", medal = "冬夜赠礼", book = "agile_escape" },
    { id = "daywalker2", prefab = "daywalker2", tier = 2, name = "拾荒疯猪", medal = "废料克星" },
    { id = "daywalker", prefab = "daywalker", tier = 3, affinity = "shadow", name = "噩梦猪人", medal = "绝望破壁", book = "despair_hammer" },
    { id = "stalker_atrium", prefab = "stalker_atrium", tier = 3, affinity = "shadow", name = "远古织影者", medal = "斩影之证", book = "shadow_curtain" },
    { id = "shadowthrall", prefab = "shadowthrall", tier = 3, affinity = "shadow", name = "墨荒三煞", medal = "墨荒清道夫", book = "void_raid" },
    { id = "worm_boss", prefab = "worm_boss", tier = 3, affinity = "shadow", name = "巨大洞穴蠕虫", medal = "深渊征服者", book = "abyss_devour" },
    { id = "alterguardian_phase3", prefab = "alterguardian_phase3", tier = 4, affinity = "lunar", name = "天体英雄", medal = "摘星者", book = "enlightened_beam" },
    { id = "mutateddeerclops", prefab = "mutateddeerclops", tier = 4, affinity = "lunar", name = "晶化巨鹿", medal = "碎晶破冬", book = "crystal_burst" },
    { id = "mutatedbearger", prefab = "mutatedbearger", tier = 4, affinity = "lunar", name = "装甲熊獾", medal = "撼月重甲", book = "lunar_stomp" },
    { id = "mutatedwarg", prefab = "mutatedwarg", tier = 4, affinity = "lunar", name = "附身座狼", medal = "月夜猎手", book = "lunar_shelter" },
    { id = "malbatross", prefab = "malbatross", tier = 2, optional = true, name = "邪天翁", medal = "逐浪者", book = "agile_escape" },
    { id = "crabking", prefab = "crabking", tier = 2, optional = true, name = "帝王蟹", medal = "破浪先锋", book = "agile_escape" },
    { id = "sharkboi", prefab = "sharkboi", tier = 2, optional = true, name = "大霜鲨", medal = "霜海勇士", book = "agile_escape" },
}
local bossByID = {}
for _, boss in ipairs(M.Bosses) do bossByID[boss.id], bossByID[boss.prefab] = boss, boss end
bossByID.scrapbook = bossByID.daywalker2
M.RiftObjectives = { lunarthrall_plant = { id = "lunarthrall_plant", prefab = "lunarthrall_plant", name = "致命亮茄", medal = "菜地守护", tier = 4, optional = true } }
bossByID.lunarthrall_plant = M.RiftObjectives.lunarthrall_plant

function M.GetBossProgress(userid)
    if type(userid) ~= "string" or userid == "" then return {} end
    local player = playerFor(userid)
    if player then return require("palcraft/boss_progress").Sync(player) end
    local s = society()
    return logistics.Copy(s and s.boss_personal[userid] or {})
end
function M.HasDefeated(userid, boss_id)
    local boss, progress = bossByID[boss_id], M.GetBossProgress(userid)
    return progress[boss and boss.id or boss_id] ~= nil
end
function M.GetTierUnlock(userid)
    local progress, tier = M.GetBossProgress(userid), 1
    local shadow = { unlocked = false, finale = false, rift = false }
    local lunar = { unlocked = false, finale = false, rift = false }
    for _, boss in ipairs(M.Bosses) do
        if progress[boss.id] and not boss.optional then
            if boss.tier == 1 then tier = math.max(tier, 2) end
            if boss.tier == 2 then tier = math.max(tier, 3) end
            if boss.tier >= 3 then tier = 4 end
        end
    end
    shadow.unlocked, shadow.finale, shadow.rift = progress.daywalker ~= nil, progress.stalker_atrium ~= nil,
        progress.shadowthrall ~= nil or progress.worm_boss ~= nil
    lunar.unlocked, lunar.finale = progress.alterguardian_phase3 ~= nil, progress.alterguardian_phase3 ~= nil
    lunar.rift = progress.mutateddeerclops ~= nil or progress.mutatedbearger ~= nil or progress.mutatedwarg ~= nil
    return { tier = tier, shadow = shadow, lunar = lunar, shadow_unlocked = shadow.finale, lunar_unlocked = lunar.finale }
end

function M.RecordBossKill(boss_prefab, killer_userid, participating_pals)
    local s, boss = society(), bossByID[boss_prefab]
    if not s or not boss or not validid(killer_userid) then return false, "UNKNOWN_BOSS" end
    local owners, heroes, seen, counts = { [killer_userid] = true }, {}, {}, {}
    for _, pal in ipairs(participating_pals or {}) do
        local data, worker = record(pal), pal and pal.components.pal_worker
        if data and alive(pal) and worker and not worker.standby and (worker.followonly or not worker.base)
            and not seen[data.id] and (counts[data.owner] or 0) < 3 then
            seen[data.id], owners[data.owner] = true, true
            counts[data.owner] = (counts[data.owner] or 0) + 1
            heroes[#heroes + 1] = require("palcraft/boss_progress").Hero(data)
            data.medals = data.medals or {}
            local awarded = false
            for _, id in ipairs(data.medals) do if id == boss.id then awarded = true break end end
            if not awarded then data.medals[#data.medals + 1] = boss.id end
            pal.components.pal_companion:ApplyRecord(data)
            require("palcraft/pal_growth").AddXp(pal, 30, "milestone")
        end
    end
    local first = s.boss_global[boss.id] == nil
    s.boss_global[boss.id] = s.boss_global[boss.id] or { first_day = day(), count = 0, heroes = heroes }
    s.boss_global[boss.id].count = s.boss_global[boss.id].count + 1
    for userid in pairs(owners) do
        s.boss_personal[userid] = M.GetBossProgress(userid)
        local entry = s.boss_personal[userid][boss.id] or { first_day = day(), count = 0, heroes = logistics.Copy(heroes) }
        entry.count = entry.count + 1
        s.boss_personal[userid][boss.id] = entry
        local player = playerFor(userid)
        if player then require("palcraft/boss_progress").Sync(player) end
    end
    return true, { first = first, heroes = heroes, owners = owners, boss = boss.id }
end

-- One observer per actual dead entity prevents team members counting one kill twice.
function M.ObserveBossDeath(target, killer)
    if not target or target._pal_boss_recorded or not target.components.health or not target.components.health:IsDead() then return false end
    local boss = bossByID[target.prefab]
    local ink = target.prefab == "shadowthrall_hands" or target.prefab == "shadowthrall_wings" or target.prefab == "shadowthrall_horns"
    if not boss and not ink then return false end
    killer = killer or playerFor(target._pal_last_player)
    local owner = killer and (killer.userid or companion(killer) and companion(killer).owner)
    if not owner then return false end
    target._pal_boss_recorded = true
    local pals, teammates = {}, { [owner] = true }
    for pal in registry.Members() do
        if alive(pal) and pal:GetDistanceSqToInst(target) <= 40 ^ 2 and (pal._pal_boss_target == target
            or pal.components.combat and pal.components.combat.target == target) then pals[#pals + 1] = pal end
    end
    for _, player in ipairs(AllPlayers or {}) do
        if player.userid and player:GetDistanceSqToInst(target) <= 40 ^ 2 and player._pal_boss_target == target then teammates[player.userid] = true end
    end
    local s = society()
    if not s then return false end
    if ink then
        local joint, complete = logistics.Copy(teammates), false
        for _, pal in ipairs(pals) do local data = record(pal) if data then joint[data.owner] = true end end
        for userid in pairs(joint) do
            s.ink_kills[userid] = s.ink_kills[userid] or {}
            s.ink_kills[userid][target.prefab] = true
            local n = 0
            for _ in pairs(s.ink_kills[userid]) do n = n + 1 end
            if n >= 3 then complete = true end
        end
        if not complete then return true end
        for userid in pairs(joint) do s.ink_kills[userid] = {} end
        boss = bossByID.shadowthrall
    end
    local ok, result = M.RecordBossKill(boss.id, owner, pals)
    if ok then
        for userid in pairs(teammates) do
            if not result.owners[userid] then
                s.boss_personal[userid] = s.boss_personal[userid] or {}
                local entry = s.boss_personal[userid][boss.id] or { first_day = day(), count = 0, heroes = result.heroes }
                entry.count = entry.count + 1
                s.boss_personal[userid][boss.id] = entry
                local player = playerFor(userid)
                if player then require("palcraft/boss_progress").Sync(player) end
            end
        end
        if boss.core then
            local item = SpawnPrefab("pc_season_core_" .. boss.core)
            if item then item.Transform:SetPosition(target.Transform:GetWorldPosition()) end
        end
        if boss.book then
            local definition = require("palcraft/pal_skills").Books["pc_skillbook_" .. boss.book]
            local book = definition and SpawnPrefab("pc_skill_book")
            if book then
                if book:SetSkillBook(boss.book, definition.tier, boss.id) then book.Transform:SetPosition(target.Transform:GetWorldPosition())
                else book:Remove() end
            end
        end
    end
    return ok
end

function M.MarkSpeciesSeen(userid, species_id)
    local s, species = society(), logistics.Optional("species")
    if not s or not validid(userid) or not species or not species.Get(species_id) then return false end
    s.species_seen[userid] = s.species_seen[userid] or {}
    s.species_seen[userid][species_id] = true
    return true
end
-- Presence in the wild is not ownership. Keep the old boolean map intact
-- because stray spawning and the yearbook depend on its exact semantics.
function M.RememberCompanion(data)
    if not data or not M.MarkSpeciesSeen(data.owner, data.species) then return false end
    local s = society()
    s.collection = s.collection or {}
    local book = s.collection[data.owner] or {}
    s.collection[data.owner] = book
    local page = book[data.species] or { owned=true, forms={} }
    book[data.species] = page
    if data.shiny then page.shiny = true end
    if data.stage == "evolved" or data.stage == "ascended" then
        page.evolved = true
        if data.shiny then page.shiny_evolved = true end
        if data.form then page.forms[data.form] = true end
    end
    return true
end
function M.HasSeenSpecies(userid, species_id)
    local s = society()
    return s and s.species_seen[userid] and s.species_seen[userid][species_id] == true or false
end

function M.TrySpawnStray(base_inst, current_day)
    local base, s = base_inst and base_inst.components.pal_base_terminal, society()
    if not base or not s or not base.owner then return false, "NO_BASE" end
    current_day = math.floor(tonumber(current_day) or day())
    local entry = s.strays[base.id]
    if entry and entry.expires <= current_day then
        local entity = s.stray_entities[base.id]
        if entity and entity:IsValid() then entity:Remove() end
        s.strays[base.id], s.stray_entities[base.id] = nil, nil
        entry = nil
    end
    if entry then return false, "STRAY_PRESENT" end
    if s.stray_days[base.id] == current_day then return false, "ALREADY_ROLLED" end
    s.stray_days[base.id] = current_day
    local districts = require("palcraft/pal_district").EvaluateBase(base_inst)
    local attraction = districts.bonuses.aroma_chance or districts.bonuses.flower_every
    if not attraction and TheSim then
        local x, y, z = base_inst.Transform:GetWorldPosition()
        for _, fire in ipairs(TheSim:FindEntities(x, y, z, base.radius, { "campfire" })) do
            if fire.components.fueled and not fire.components.fueled:IsEmpty()
                and not (fire.components.heater and fire.components.heater.iscooler) then attraction = true break end
        end
    end
    if not attraction or math.random() >= 0.15 then return false, "NO_VISITOR" end
    local pool = {}
    for id, seen in pairs(s.species_seen[base.owner] or {}) do
        local def = require("palcraft/species").Get(id)
        if seen and def and def.wild_prefab then pool[#pool + 1] = id end
    end
    table.sort(pool)
    if #pool == 0 then return false, "NO_SEEN_SPECIES" end
    local id = pool[math.random(#pool)]
    local species = require("palcraft/species").Get(id)
    local traits = logistics.Optional("pal_traits")
    local rolled = traits and traits.RollWild and traits.RollWild(id, { stray = true }) or {}
    entry = { id = require("palcraft/career_data").ID("stray"), species = id, owner = base.owner,
        arrived = current_day, expires = current_day + 2, wish_met = false,
        shiny = rolled.shiny == true, abilities = rolled.abilities or {} }
    local stray = SpawnPrefab(species.wild_prefab)
    if not stray then return false, "SPAWN_FAILED" end
    local x, y, z = base_inst.Transform:GetWorldPosition()
    local angle = math.random() * 2 * math.pi
    local px, pz = x + math.cos(angle) * 12, z + math.sin(angle) * 12
    if not require("palcraft/rules").SafeGround(px, y, pz) then stray:Remove() return false, "NO_SAFE_GROUND" end
    stray.Transform:SetPosition(px, y, pz)
    stray:AddTag("pal_stray")
    if id == "shadow_monkey" then stray:AddTag("nightmare") end
    stray:AddTag("notarget")
    if stray.components.combat then
        stray.components.combat:SetTarget(nil)
        stray.components.combat:SetDefaultDamage(0)
        stray.components.combat:SetRetargetFunction(2, function() return nil end)
        stray.components.combat:SetKeepTargetFunction(function() return false end)
    end
    stray._pal_stray_base = base.id
    stray._pal_stray_shiny = entry.shiny
    s.strays[base.id], s.stray_entities[base.id] = entry, stray
    M.ScheduleStrayExpiry(base.id, stray)
    return stray, logistics.Copy(entry)
end

function M.ScheduleStrayExpiry(baseid, stray)
    local s = society()
    local entry = s and s.strays[baseid]
    if not entry or not stray then return end
    if stray._pal_expiry_task then stray._pal_expiry_task:Cancel() end
    local remaining = math.max(0, entry.expires - day() - (TheWorld.state.time or 0)) * 480
    stray._pal_expiry_task = stray:DoTaskInTime(remaining, function()
        if s.stray_entities[baseid] == stray then s.strays[baseid], s.stray_entities[baseid] = nil, nil end
        stray:Remove()
    end)
end

function M.MeetStrayWish(stray, player, food_or_pal)
    local s, baseid = society(), stray and stray._pal_stray_base
    local entry = s and s.strays[baseid]
    local base = baseid and registry.Base(baseid)
    if not entry or not base or not logistics.CanManage(base.components.pal_base_terminal, player)
        or player:GetDistanceSqToInst(stray) > 6 ^ 2 or entry.expires <= day() then return false end
    local food = food_or_pal and food_or_pal.components.edible
    if food and M.IsMeal(player, food_or_pal) then
        local piece = require("palcraft/items").TakeOne(food_or_pal)
        if not piece then return false end
        piece:Remove()
        entry.wish_met = true
    elseif companion(food_or_pal) and record(food_or_pal).species == entry.species
        and access.CanUse(base, companion(food_or_pal).owner) and food_or_pal:GetDistanceSqToInst(stray) <= 6 ^ 2 then entry.wish_met = true end
    return entry.wish_met
end
function M.IsMeal(player, item)
    return item and item:IsValid() and item:HasTag("preparedfood") and item.components.edible
        and item.components.inventoryitem and not item.components.inventoryitem.islockedinslot
        and item.components.inventoryitem:GetGrandOwner() == player
        and not (item.components.perishable and item.components.perishable:GetPercent() <= 0)
end
function M.FindMeal(player)
    local meal
    require("palcraft/items").Visit(player.components.inventory, function(item)
        if not meal and M.IsMeal(player, item) then meal = item end
    end)
    return meal
end

function M.AdoptStray(stray_inst, player, empty_sphere)
    local s, baseid = society(), stray_inst and stray_inst._pal_stray_base
    local entry, base = s and s.strays[baseid], baseid and registry.Base(baseid)
    local capture = empty_sphere and empty_sphere:IsValid() and empty_sphere.components.pal_capture
    if not entry or not base or not logistics.CanManage(base.components.pal_base_terminal, player)
        or not stray_inst:IsValid() or stray_inst.components.health and stray_inst.components.health:IsDead()
        or player:GetDistanceSqToInst(stray_inst) > 6 ^ 2 then return false, "NO_PERMISSION" end
    if entry.busy or entry.expires <= day() or not entry.wish_met then return false, "MEET_WISH_FIRST" end
    if not capture or capture.record or capture.binding or capture._flight or not capture:IsHeldBy(player) then return false, "EMPTY_SPHERE_REQUIRED" end
    entry.busy = true
    local clean = require("palcraft/record").New(entry.species, player.userid, { id = entry.id, origin = "adopted",
        roll = { nature = "gentle", abilities = entry.abilities, shiny = entry.shiny } })
    if not clean then entry.busy = nil return false, "INVALID_RECORD" end
    local ok = pcall(capture.SetRecord, capture, clean)
    if not ok or not capture.record then
        pcall(require("components/pal_capture").SetRecord, capture, nil)
        entry.busy = nil
        return false, "SPHERE_FAILED"
    end
    s.strays[baseid], s.stray_entities[baseid] = nil, nil
    M.RememberCompanion(clean)
    stray_inst:Remove()
    return true
end

M.TributeCategories = {
    timber = { name = "林木箱", cost = { log = 40 }, rewards = { "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere" } },
    meals = { name = "料理箱", cost = { meatballs = 10 }, rewards = { "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere" } },
    honey_ore = { name = "蜂蜜矿石箱", cost = { honey = 10, rocks = 20 }, rewards = { "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere" } },
}
M.TributeBooks = { "work_chant", "bulk_haul", "tidy_pickup", "sample_sort", "pollen_mist", "fragrant_company" }
local function weekly(userid)
    local s = society()
    if not s then return nil end
    local week = math.floor(day() / 7)
    local row = s.tribute_weeks[userid]
    if not row or row.week ~= week then row = { week = week, count = 0, categories = {} } s.tribute_weeks[userid] = row end
    return row
end
function M.GetTributeWeek(userid) return logistics.Copy(weekly(userid) or { week = 0, count = 0, categories = {} }) end

function M.PackTributeCrate(player, container, category)
    local box = container and (container.inst or container)
    local baseinst = box and player and access.BaseFor(box, player.userid)
    local base = baseinst and baseinst.components.pal_base_terminal
    local def = M.TributeCategories[category]
    if not def or not logistics.CanManage(base, player) or base.level < 2 or not logistics.IsWarehouse(box)
        or not logistics.AllowsWithdrawal(base, box) or player:GetDistanceSqToInst(box) > 6 ^ 2 then return false, "NO_PERMISSION" end
    if base.tribute_busy then return false, "BUSY" end
    local week = weekly(player.userid)
    if week.count >= 3 or week.categories[category] then return false, "WEEKLY_LIMIT" end
    base.tribute_busy = true
    local crate = SpawnPrefab("pc_tribute_crate")
    if not crate then base.tribute_busy = nil return false, "SPAWN_FAILED" end
    local escrow = logistics.Extract({ { inst = box, component = box.components.container, base = base } }, def.cost)
    if not escrow then crate:Remove() base.tribute_busy = nil return false, "RESERVE_FLOOR" end
    local serial = require("palcraft/career_data").ID("tribute")
    if not crate.SetTribute or not crate:SetTribute({ id = serial, owner = player.userid, base = base.id, category = category }) then
        logistics.Rollback(escrow) crate:Remove() base.tribute_busy = nil return false, "CRATE_UNAVAILABLE"
    end
    society().tribute_crates[serial] = logistics.Copy(crate._pal_tribute)
    logistics.ConsumeEscrow(escrow, base)
    crate.Transform:SetPosition(player.Transform:GetWorldPosition())
    player.components.inventory:GiveItem(crate)
    base.tribute_busy = nil
    return crate
end

function M.SubmitTribute(player, crate_inst)
    local data, s = crate_inst and crate_inst._pal_tribute, society()
    if not data or not s or data.owner ~= (player and player.userid) or data.submitted or data.busy
        or not s.tribute_crates[data.id] or s.tribute_redeemed[data.id] then return false, "INVALID_CRATE" end
    local baseinst = registry.Base(data.base)
    if not baseinst or not access.CanUse(baseinst, player.userid) then return false, "NO_PERMISSION" end
    local invitem, carrier = crate_inst.components.inventoryitem, nil
    local holder = invitem and invitem:GetGrandOwner()
    if holder == player then carrier = player
    elseif alive(holder) and record(holder).owner == player.userid and record(holder).species == "beefalo" then carrier = holder end
    if not carrier then return false, "CRATE_NOT_HELD" end
    local king
    local x, y, z = carrier.Transform:GetWorldPosition()
    for _, inst in ipairs(TheSim:FindEntities(x, y, z, 8, { "king" })) do if inst.prefab == "pigking" then king = inst break end end
    if not king then return false, "PIGKING_REQUIRED" end
    local week, def = weekly(player.userid), M.TributeCategories[data.category]
    if not def or week.count >= 3 or week.categories[data.category] then return false, "WEEKLY_LIMIT" end
    data.busy = true
    local book = math.random() < 0.5
    local reward = SpawnPrefab(book and "pc_skill_book" or def.rewards[math.random(#def.rewards)])
    if not reward then data.busy = nil return false, "SPAWN_FAILED" end
    if book and (not reward.SetSkillBook or not reward:SetSkillBook(M.TributeBooks[math.random(#M.TributeBooks)], 1, "tribute")) then reward:Remove() data.busy = nil return false, "BOOK_UNAVAILABLE" end
    week.count, week.categories[data.category] = week.count + 1, true
    s.tribute_redeemed[data.id], s.tribute_crates[data.id], data.submitted = true, nil, true
    for pal in registry.Owned(player.userid) do
        if alive(pal) and pal:GetDistanceSqToInst(baseinst) <= baseinst.components.pal_base_terminal.radius ^ 2 then
            require("palcraft/pal_growth").AddXp(pal, 30, "milestone")
        end
    end
    crate_inst:Remove()
    reward.Transform:SetPosition(king.Transform:GetWorldPosition())
    player.components.inventory:GiveItem(reward)
    return true, reward.prefab
end

function M.DispatchTribute(player, crate, bull, king)
    local data, pal = crate and crate._pal_tribute, record(bull)
    local worker = bull and bull.components.pal_worker
    if not data or not pal or pal.owner ~= (player and player.userid) or pal.species ~= "beefalo" or not alive(bull)
        or not worker or not worker.base or worker.base.components.pal_base_terminal.id ~= data.base
        or bull:GetDistanceSqToInst(player) > 12 ^ 2 or not king or not king:IsValid() or king.prefab ~= "pigking"
        or data.owner ~= player.userid or not crate.components.inventoryitem or crate.components.inventoryitem:GetGrandOwner() ~= player
        or not worker:CanTakeOrder() then return false, "DELIVERY_UNAVAILABLE" end
    local week = weekly(player.userid)
    if not week or week.count >= 3 or week.categories[data.category] then return false, "WEEKLY_LIMIT" end
    if bull.components.inventory:CanAcceptCount(crate, 1) < 1 then return false, "BULL_BAG_FULL" end
    local parcel = crate.components.inventoryitem:RemoveFromOwner(true)
    if not parcel then return false, "CRATE_NOT_HELD" end
    if not bull.components.inventory:GiveItem(parcel) then
        if parcel:IsValid() then player.components.inventory:GiveItem(parcel) end
        return false, "BULL_BAG_FULL"
    end
    worker:CancelJob() worker.standby = false
    worker.tribute_delivery = { id = data.id, king = king }
    worker:Assign({ kind = "tribute", target = king, field = true })
    return true
end

M.Duos = {
    { id = "golden_loggers", name = "黄金伐木队", species = { "pigman", "beefalo" }, event = "handoff" },
    { id = "shield_medic", name = "坚盾医护", species = { "beefalo|rocky", "bee" }, event = "heal" },
    { id = "warm_cold_chefs", name = "冷暖双厨", species = { "firehound", "icehound" }, event = "cooked" },
    { id = "farm_trio", name = "田间三宝", species = { "grassgekko", "butterfly", "bunnyman" }, event = "farm" },
    { id = "night_hunters", name = "暗夜双猎", species = { "hound", "spider_warrior" }, event = "combat" },
    { id = "storm_escort", name = "雷雨护航", species = { "lightninggoat", "otter" }, event = "storm" },
    { id = "deep_miners", name = "深渊采掘", species = { "rocky", "mole" }, event = "mine" },
    { id = "honey_garden", name = "蜜香花苑", species = { "bee", "butterfly" }, event = "apiary" },
    { id = "wind_delivery", name = "疾风快递", species = { "crow", "beefalo" }, event = "delivered" },
    { id = "tempered_forge", name = "冰火重铸", species = { "lavae", "penguin" }, event = "smelted" },
    { id = "forest_shadows", name = "林间双影", species = { "pigman", "leif" }, event = "replant" },
    { id = "warehouse_keepers", name = "仓库双管家", species = { "catcoon", "rabbit" }, event = "sorted" },
}
local function matches(pattern, id) return ("|" .. pattern .. "|"):find("|" .. id .. "|", 1, true) ~= nil end
local function pairMatches(duo, a, b)
    return matches(duo.species[1], a.species) and matches(duo.species[2], b.species)
        or matches(duo.species[2], a.species) and matches(duo.species[1], b.species)
end

-- Quote a two-member bonus without committing a handshake before the effect.
function M.CanPair(pal_a, pal_b, event)
    local a, b = record(pal_a), record(pal_b)
    if not a or not b or a.id == b.id or not society() or not alive(pal_a) or not alive(pal_b)
        or pal_a:GetDistanceSqToInst(pal_b) > 20 ^ 2 or not access.CanShare(pal_a, pal_b) then return false end
    for _, duo in ipairs(M.Duos) do
        if not duo.species[3] and event == duo.event and pairMatches(duo, a, b) then return true end
    end
    return false
end
function M.TriggerDuoHandshake(pal_a, pal_b)
    local a, b, s = record(pal_a), record(pal_b), society()
    if not a or not b or a.id == b.id or not s or not alive(pal_a) or not alive(pal_b)
        or pal_a:GetDistanceSqToInst(pal_b) > 20 ^ 2 or not access.CanShare(pal_a, pal_b) then return false end
    local wa, wb = pal_a.components.pal_worker, pal_b.components.pal_worker
    local ea, eb = wa and wa.last_activity, wb and wb.last_activity
    if not ea or not eb or ea.kind ~= eb.kind or ea.site ~= eb.site or math.abs(ea.time - eb.time) > 60 then return false end
    for _, duo in ipairs(M.Duos) do
        if duo.species[3] and ea.kind == duo.event then
            local group, owners = {}, {}
            for pal in registry.Peers(pal_a) do
                local data, w = record(pal), pal.components.pal_worker
                local activity = w and w.last_activity
                if data and alive(pal) and activity and activity.kind == ea.kind and activity.site == ea.site and GetTime() - activity.time <= 60 then
                    for slot, pattern in ipairs(duo.species) do if matches(pattern, data.species) then group[slot], owners[data.owner] = pal, true end end
                end
            end
            if group[1] and group[2] and group[3] then
                for owner in pairs(owners) do s.duos[owner] = s.duos[owner] or {} s.duos[owner][duo.id] = true end
                pal_a:PushEvent("pal_duo_handshake", { id = duo.id, name = duo.name, partner = pal_b })
                if pal_a.components.talker then pal_a.components.talker:Say(duo.name .. "！") end
                return true, duo.id
            end
        end
        if ea.kind == duo.event and pairMatches(duo, a, b) then
            if duo.species[3] then
                local third
                for pal in registry.Peers(pal_a) do
                    local data, worker = record(pal), pal.components.pal_worker
                    if data and matches(duo.species[3], data.species) and worker and worker.last_activity
                        and worker.last_activity.site == ea.site and worker.last_activity.kind == ea.kind then third = true break end
                end
                if not third then return false end
            end
            for _, data in ipairs({ a, b }) do
                s.duos[data.owner] = s.duos[data.owner] or {}
                s.duos[data.owner][duo.id] = true
            end
            for _, pair in ipairs({ { pal_a, b.id }, { pal_b, a.id } }) do
                pair[1].components.pal_genetics.career.partner = pair[2]
                if pair[1].components.pal_career then pair[1].components.pal_career.profile.buddy = pair[2] end
            end
            if duo.id == "golden_loggers" then
                for _, pal in ipairs({ pal_a, pal_b }) do pal.components.pal_companion:AddMood(4) end
            end
            pal_a:PushEvent("pal_duo_handshake", { id = duo.id, name = duo.name, partner = pal_b })
            if pal_a.components.pal_career then pal_a.components.pal_career:Emote(duo.name .. "！", true) end
            return true, duo.id
        end
    end
    return false
end

function M.RegisterMentor(owner_userid, pal_inst, shared)
    local data, s = record(pal_inst), society()
    if not data or not s or data.owner ~= owner_userid or data.level ~= 20 or not alive(pal_inst) then return false, "LEVEL_20_REQUIRED" end
    if shared == nil then s.mentors[data.id] = nil return true end
    local worker = pal_inst.components.pal_worker
    if not worker or not worker.base or not access.CanUse(worker.base, owner_userid) then return false, "SAME_CAMP_REQUIRED" end
    s.mentors[data.id] = { owner = owner_userid, shared = shared == true, species = data.species,
        base = worker.base.components.pal_base_terminal.id, paused = false }
    return true
end
function M.MentorTeach(mentor_inst, apprentice_inst, skill_id)
    local a, b, s = record(mentor_inst), record(apprentice_inst), society()
    local entry = a and s and s.mentors[a.id]
    local wa, wb = mentor_inst and mentor_inst.components.pal_worker, apprentice_inst and apprentice_inst.components.pal_worker
    if not entry or entry.paused or a.level ~= 20 or not b or b.level >= 20 or a.id == b.id
        or not alive(mentor_inst) or not alive(apprentice_inst) or not wa or not wb or wa.base ~= wb.base or not wa.base
        or entry.owner ~= a.owner or not access.CanUse(wa.base, a.owner)
        or wa.base.components.pal_base_terminal.id ~= entry.base or not access.CanUse(wa.base, b.owner)
        or a.owner ~= b.owner and not entry.shared then return false, "MENTOR_UNAVAILABLE" end
    local skills = require("palcraft/pal_skills")
    if not skills.CanDemonstrate(mentor_inst, apprentice_inst) or not wa.last_activity or not wb.last_activity
        or wa.last_activity.kind ~= wb.last_activity.kind or wa.last_activity.site ~= wb.last_activity.site
        or GetTime() - wa.last_activity.time > 15 or GetTime() - wb.last_activity.time > 15
        or mentor_inst.components.combat.target or apprentice_inst.components.combat.target then return false, "SAFE_DEMONSTRATION_REQUIRED" end
    if not skills.Knows(mentor_inst, skill_id) then return false, "MENTOR_SKILL_REQUIRED" end
    if not skills.Compatible(mentor_inst, skill_id) or not skills.Compatible(apprentice_inst, skill_id) then
        return false, "SKILL_INCOMPATIBLE"
    end
    local allowed, why = skills.CanLearn(apprentice_inst, skill_id)
    if not allowed and why ~= "KNOWN" then return false, why end
    s.lessons[b.id] = s.lessons[b.id] or {}
    local lesson = s.lessons[b.id][skill_id]
    if not lesson or lesson.mentor ~= a.id then
        if skills.Knows(apprentice_inst, skill_id) then return false, "KNOWN" end
        lesson = { mentor = a.id, count = 0 }
    end
    if lesson.last == wa.last_activity.serial or lesson.last_pupil == wb.last_activity.serial then
        return false, "NEW_DEMONSTRATION_REQUIRED"
    end
    if lesson.complete then return true, lesson.count end
    if wa.last_activity.mentored or wb.last_activity.mentored then return false, "NEW_DEMONSTRATION_REQUIRED" end
    wa.last_activity.mentored, wb.last_activity.mentored = true, true
    lesson.last, lesson.last_pupil = wa.last_activity.serial, wb.last_activity.serial
    lesson.count = math.min(3, lesson.count + 1)
    s.lessons[b.id][skill_id] = lesson
    if lesson.count == 3 then
        if not skills.Knows(apprentice_inst, skill_id) and not skills.Learn(apprentice_inst, skill_id) then
            return false, "SKILL_INCOMPATIBLE"
        end
        lesson.complete = true
        local growth = logistics.Optional("pal_growth")
        if growth and growth.AddXp then growth.AddXp(apprentice_inst, 20, "milestone") end
    end
    return true, lesson.count
end

function M.CheckRiftDefense(base_inst, world_state)
    local base = base_inst and base_inst.components.pal_base_terminal
    local result = { guards = {}, harvesters = {}, acid_protected = {}, moths = {} }
    if not base then return result end
    world_state = world_state or TheWorld.state
    for pal in pairs(base.workers or {}) do
        local data, w = record(pal), pal.components.pal_worker
        if data and alive(pal) and w and not w.standby then
            w.rift_guard, w.rift_harvest = nil, nil
            local modifiers = require("palcraft/pal_gear").GetModifiers(pal)
            local shadow = modifiers.faction == "shadow"
            local brilliant = modifiers.faction == "lunar" and modifiers.acid_immune == true
                and (modifiers.planar_defense or 0) > 0
            if world_state.lunar_rift or world_state.lunarrifts then
                if shadow and w:Level("guard") > 0 then result.guards[#result.guards + 1] = data.id w.rift_guard = true end
                if w:Level("haul") > 0 or w:Level("gather") > 0 then result.harvesters[#result.harvesters + 1] = data.id w.rift_harvest = true end
            else w.rift_guard, w.rift_harvest = nil, nil end
            if brilliant then result.acid_protected[#result.acid_protected + 1] = data.id end
            pal._pal_acid_immune, pal._pal_lunacy_immune = brilliant == true, brilliant == true
            if brilliant then pal:AddTag("acidrainimmune") else pal:RemoveTag("acidrainimmune") end
            if pal.components.acidlevel and pal.components.acidlevel.SetIgnoreAcidRain then pal.components.acidlevel:SetIgnoreAcidRain(brilliant == true) end
            if data.species == "moonmoth" or data.species == "lunar_moth" then
                result.moths[#result.moths + 1] = data.id
                pal._pal_dispels_shadow_fog = true
                if pal.Light then pal.Light:Enable(true) end
                pal:PushEvent("pal_disperse_shadow_fog", { radius = 12 })
            end
        end
    end
    return result
end

M.BuildingRecipes = {
    { prefab = "pc_dark_terminal", tech = "SCIENCE_ONE", cost = { boards = 4, cutstone = 2, nightmarefuel = 2 }, icon = "terminal" },
    { prefab = "pc_pal_bed", tech = "SCIENCE_ONE", cost = { boards = 2, cutgrass = 10 }, icon = "bed" },
    { prefab = "pc_pal_bed_improved", tech = "SCIENCE_TWO", cost = { boards = 4, cutgrass = 10, silk = 2 }, icon = "bed_upgraded" },
    { prefab = "pc_shadow_spa", tech = "MAGIC_THREE", cost = { cutstone = 6, nightmarefuel = 10, purplegem = 1 }, icon = "spa" },
    { prefab = "pc_pal_feeder", tech = "SCIENCE_ONE", cost = { boards = 2, rope = 2 }, icon = "feeder" },
    { prefab = "pc_flesh_nursery", tech = "SCIENCE_TWO", level = 2, cost = { boards = 4, cutstone = 4, honey = 6 }, icon = "nursery" },
    { prefab = "pc_pal_furnace", tech = "SCIENCE_TWO", cost = { cutstone = 6, goldnugget = 4, charcoal = 6 }, icon = "furnace" },
    { prefab = "pc_pal_archive", tech = "SCIENCE_TWO", level = 2, cost = { boards = 6, papyrus = 2, goldnugget = 2 }, icon = "archive" },
    { prefab = "pc_pal_workpost", tech = "SCIENCE_ONE", cost = { boards = 2, papyrus = 1 }, icon = "workpost" },
    { prefab = "pc_pal_supply_crate", tech = "SCIENCE_ONE", cost = { boards = 3, rope = 1 }, icon = "pal_supply_crate" },
    { prefab = "pc_pal_vein", tech = "ANCIENT_FOUR", ancient = true, cost = { pc_season_core_spring = 1, pc_season_core_summer = 1,
        pc_season_core_autumn = 1, pc_season_core_winter = 1 }, icon = "vein" },
}
function M.CanBuild(player, id, pos)
    local def
    for _, recipe in ipairs(M.BuildingRecipes) do if recipe.prefab == id then def = recipe break end end
    if not def then return true end
    if not player then return false, "NO_PLAYER" end
    local base = access.BaseFor(player, player.userid)
    if def.level and (not base or base.components.pal_base_terminal.level < def.level) then return false, "NEED_CAMP_LEVEL" end
    if def.ancient then
        pos = pos or player:GetPosition()
        local complete = false
        for _, inst in ipairs(TheSim:FindEntities(pos.x, pos.y or 0, pos.z, 16, nil, { "INLIMBO" })) do
            if inst:IsValid() and inst.prefab == "ancient_altar" then complete = true break end
        end
        if not complete then return false, "NEED_COMPLETE_ANCIENT_ALTAR" end
    end
    return true
end
function M.Install(env)
    if M._installed then return end
    M._installed = true
    local G, ui = env.GLOBAL or _G, require("palcraft/forgeui")
    require("palcraft/boss_progress").Install(env)
    if env.AddRecipe2 then
        for _, definition in ipairs(M.BuildingRecipes) do
            local def, ingredients = definition, {}
            for prefab, count in pairs(def.cost) do ingredients[#ingredients + 1] = env.Ingredient(prefab, count) end
            table.sort(ingredients, function(a, b) return a.type < b.type end)
            local atlas, image = ui.Resolve(def.icon)
            env.AddRecipe2(def.prefab, ingredients, G.TECH[def.tech], { placer = def.prefab .. "_placer", atlas = atlas, image = image,
                canbuild = function(_, player, pos) return M.CanBuild(player, def.prefab, pos) end }, { "STRUCTURES" })
        end
    end
    env.AddComponentPostInit("builder", function(builder)
        for _, method in ipairs({ "CanBuild", "DoBuild" }) do
            local name, original = method, builder[method]
            if original then builder[method] = function(self, id, ...)
                local pos = name == "DoBuild" and select(1, ...) or nil
                local ok, reason = M.CanBuild(self.inst, id, pos)
                if not ok then return false, reason end
                return original(self, id, ...)
            end end
        end
    end)
    if env.AddPrefabPostInit then
        local observed = {}
        for _, boss in ipairs(M.Bosses) do observed[boss.prefab] = true end
        observed.lunarthrall_plant = true
        for _, prefab in ipairs({ "shadowthrall_hands", "shadowthrall_wings", "shadowthrall_horns" }) do observed[prefab] = true end
        for prefab in pairs(observed) do env.AddPrefabPostInit(prefab, function(inst)
            if TheWorld.ismastersim then inst:ListenForEvent("death", function(_, event) M.ObserveBossDeath(inst, event and event.afflicter) end) end
        end) end
    end
    if env.AddAction and env.AddComponentAction and env.AddStategraphActionHandler then
        local submit = env.AddAction("PC_SUBMIT_TRIBUTE", "交猪王贡箱", function(act)
            return act.target and act.target.prefab == "pigking" and M.SubmitTribute(act.doer, act.invobject) or false
        end)
        env.AddComponentAction("USEITEM", "inventoryitem", function(inst, _, target, actions)
            if inst:HasTag("pal_tribute_crate") and target and target.prefab == "pigking" then actions[#actions + 1] = submit end
        end)
        env.AddStategraphActionHandler("wilson", G.ActionHandler(submit, "give"))
        env.AddStategraphActionHandler("wilson_client", G.ActionHandler(submit, "give"))
    end
    if env.AddPrefabPostInitAny then env.AddPrefabPostInitAny(function(inst)
        if not TheWorld or not TheWorld.ismastersim or not inst:HasTag("preparedfood") then return end
        local save, load = inst.OnSave, inst.OnLoad
        inst.OnSave = function(item, data)
            local refs = save and save(item, data)
            data.pal_camp_aroma = item._pal_camp_aroma == true
            return refs
        end
        inst.OnLoad = function(item, saved)
            if load then load(item, saved) end
            if saved and saved.pal_camp_aroma then require("palcraft/field_skills").TagAroma(item) end
        end
    end) end
end
return M
