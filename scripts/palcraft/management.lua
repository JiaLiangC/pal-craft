local registry = require("palcraft/registry")
local logistics = require("palcraft/logistics")
local access = require("palcraft/access")
local world = require("palcraft/pal_world_loop")
local M = {}
local function terminal(inst) return inst and (inst.components and inst.components.pal_base_terminal or inst) end
local function society() return TheWorld.components.pal_society end
local function findOwned(base, player, id)
    local pet = registry.Pal(id)
    return pet and pet.components.pal_companion.owner == player.userid
        and (pet.components.pal_worker.base == base.inst or pet:GetDistanceSqToInst(base.inst) <= base.radius ^ 2) and pet or nil
end
local function findInventory(player, predicate)
    local result, inv = nil, player.components.inventory
    local function scan(slots)
        for _, item in pairs(slots or {}) do
            if item:IsValid() then
                if predicate(item) then result = item return end
                if item.prefab == "pc_sphere_bag" and item.components.container then scan(item.components.container.slots) if result then return end end
            end
        end
    end
    scan({ inv:GetActiveItem() })
    if not result then scan(inv.itemslots) end
    if not result then local pack = inv:GetOverflowContainer() scan(pack and pack.slots) end
    return result
end
function M.Authorize(player, baseid)
    if type(baseid) ~= "string" or #baseid > 128 then return nil end
    local base = terminal(registry.Base(baseid))
    return logistics.CanManage(base, player) and base or nil
end
local function upgradeSnapshot(base, player, route)
    local quote, sources = base:UpgradeQuote(player.userid,route), logistics.Sources(base, player)
    quote.technology_ready = quote.max or base:HasTechnology(player, quote.technology)
    quote.missing = {}
    for prefab, required in pairs(quote.materials) do
        local count = 0
        for _, source in ipairs(sources) do
            count = count + (source.base and logistics.Available(base, source.inst, prefab)
                or require("palcraft/items").Count(source.component, prefab, false))
        end
        if count < required then quote.missing[prefab] = required - count end
    end
    if quote.alternatives and #quote.alternatives > 0 then
        local enough = false
        for _, alternative in ipairs(quote.alternatives) do
            local found = true
            for prefab, required in pairs(alternative) do
                local count = 0
                for _, source in ipairs(sources) do count = count + (source.base and logistics.Available(base, source.inst, prefab)
                    or require("palcraft/items").Count(source.component, prefab, false)) end
                found = found and count >= required
            end
            enough = enough or found
        end
        if not enough then quote.missing.boss_drop = 1 end
    end
    quote.available = not quote.max and quote.boss_ready and quote.technology_ready and next(quote.missing) == nil
    quote.reason = not quote.available and (not quote.boss_ready and quote.boss_hint or not quote.technology_ready and "需要靠近对应科技站" or "请备齐升级材料") or nil
    return quote
end
function M.BuildCampSnapshot(base_inst, player)
    local base = terminal(base_inst)
    if not logistics.CanManage(base, player) then return { closed = true, message = "请靠近有权使用的监工台" } end
    local s = society()
    local districts = require("palcraft/pal_district").EvaluateBase(base.inst)
    local snapshot = { version = 4, id = base.id, owner = base.owner, level = base.level,
        workers_limit = base:WorkerLimit(), followers_limit = base:FollowerLimit(), upgrade = upgradeSnapshot(base, player),
        industry_upgrade = base.level>=2 and base.level<5 and upgradeSnapshot(base,player,"industry") or nil,
        districts = districts, partners = {}, stations = {},
        logistics = logistics.Snapshot(base), season_supply = logistics.SeasonSupply(base, base.supply_preset, base.supply_days or 5),
        tribute = { categories = logistics.Copy(world.TributeCategories), week = world.GetTributeWeek(player.userid) },
        bosses = {}, boss_progress = world.GetBossProgress(player.userid), tier_unlock = world.GetTierUnlock(player.userid),
        duos = logistics.Copy(world.Duos), mentors = {}, strays = {}, revival = require("palcraft/revival").Snapshot(base, player),
        offscreen_summary = logistics.Copy(base.offscreen_summary), squads = logistics.Copy(base.squads[player.userid] or {}),
        notifications = logistics.Copy(s and s.notifications[player.userid] or { mode = "normal", muted = {} }),
        members = logistics.Copy(base.members), production_targets = logistics.Copy(base.production_targets),
        views = { "A01", "A02", "A03", "B01", "B02", "C01", "D01", "D02", "E02", "F01" },
        supply_preview = logistics.Copy(base.supply_preview), nurseries = {}, orphaned_incubations = {}, furnaces = {}, veins = {} }
    local seen = {}
    local function add(pet)
        if not pet:IsValid() or seen[pet] or not pet.components.pal_companion then return end
        seen[pet] = true
        local data, worker = pet.components.pal_companion:GetRecord(), pet.components.pal_worker
        if not data or not base:IsMember(data.owner) then return end
        snapshot.partners[#snapshot.partners + 1] = { id = data.id, record = data, name = data.nickname,
            owned = data.owner == player.userid, state = worker and worker.status, status = worker and worker.status_text,
            action = worker and worker.fix_action, plan = worker and logistics.Copy(worker.plan),
            last_plan = worker and logistics.Copy(worker.last_plan), follow = worker and worker.followonly == true,
            scavenge = worker and worker.scavenge == true, stationed = worker and worker.base == base.inst }
    end
    for pet in pairs(base.workers) do add(pet) end
    for pet in registry.Owned(player.userid) do if pet:GetDistanceSqToInst(base.inst) <= base.radius ^ 2 then add(pet) end end
    table.sort(snapshot.partners, function(a, b) return a.id < b.id end)
    snapshot.pals = snapshot.partners
    for _, boss in ipairs(world.Bosses) do
        local row = logistics.Copy(boss)
        row.personal = snapshot.boss_progress[boss.id]
        row.global = s and logistics.Copy(s.boss_global[boss.id])
        snapshot.bosses[#snapshot.bosses + 1] = row
    end
    for id, mentor in pairs(s and s.mentors or {}) do
        if mentor.base == base.id and (mentor.owner == player.userid or mentor.shared) then
            local row = logistics.Copy(mentor) row.id = id
            snapshot.mentors[#snapshot.mentors + 1] = row
        end
    end
    if s and s.strays[base.id] then
        local stray = logistics.Copy(s.strays[base.id])
        local entity = s.stray_entities[base.id]
        stray.guid = entity and entity:IsValid() and entity.GUID or nil
        snapshot.strays[#snapshot.strays + 1] = stray
    end
    for station in registry.Stations() do
        if station:IsValid() and station.components.pal_workplace and station.components.pal_workplace.base == base.id then
            local site = station.components.pal_workplace
            snapshot.stations[#snapshot.stations + 1] = { id = site.id, prefab = station.prefab, role = site.role,
                capacity = site.capacity, quality = site.quality, primary = logistics.Copy(site.primary), residents = logistics.Copy(site.residents) }
        end
    end
    local x, y, z = base.inst.Transform:GetWorldPosition()
    local entities = TheSim:FindEntities(x, y, z, base.radius, nil, { "INLIMBO" })
    snapshot.guard_posts, snapshot.guard_posts_omitted = require("palcraft/defense").Posts(base, entities)
    for _, inst in ipairs(entities) do
        if inst.components.pal_nursery and access.BaseFor(inst, inst.components.pal_nursery.owner) == base.inst then
            local nursery = inst.components.pal_nursery
            local a, b, _, advanced, guaranteed, why = nursery:Parents()
            local plan = nursery.plan
            snapshot.nurseries[#snapshot.nurseries + 1] = { guid = inst.GUID, id = nursery.id, owner = nursery.owner,
                parents = a and { a, b } or nil, advanced = advanced, guaranteed = guaranteed,
                plan = plan and nursery.revision, trait1 = plan and plan.trait1, trait2 = plan and plan.trait2,
                approved1 = plan ~= nil and nursery.authorizations[1] == nursery.revision,
                approved2 = plan ~= nil and nursery.authorizations[2] == nursery.revision,
                recipient = plan and plan.recipient,
                remaining = nursery.endtime and math.max(0, nursery.endtime - GetTime()), duration = nursery.duration,
                ready = a ~= nil, reason = why,
                misses = nursery:Misses(a and a.owner or player.userid) }
        end
        if inst.components.pal_furnace then snapshot.furnaces[#snapshot.furnaces + 1] = { guid = inst.GUID,
            progress = inst.components.pal_furnace.progress, recipe = inst.components.pal_furnace.recipe, selected_recipe = inst.components.pal_furnace.selected_recipe } end
        if inst:HasTag("pal_regenerative_vein") then snapshot.veins[#snapshot.veins + 1] = { guid = inst.GUID, durability = inst.durability, pending_regrow = inst.pending_regrow } end
    end
    for id, lock in pairs(s and s.breeding_locks or {}) do
        if lock.orphaned and lock.offspring and lock.offspring.owner == player.userid then snapshot.orphaned_incubations[#snapshot.orphaned_incubations + 1] = { id = id, remaining = lock.remaining } end
    end
    snapshot.routes = require("palcraft/work_plan").Areas(base)
    snapshot.season = { name = TheWorld.state.season, days_remaining = TheWorld.state.remainingdaysinseason }
    return require("palcraft/snapshot").Camp(snapshot, base, player)
end
function M.Snapshot(base, message, player)
    local result = M.BuildCampSnapshot(base, player)
    result.message = message
    return result
end

local function nearbyArchive(base, player)
    local x, y, z = base.inst.Transform:GetWorldPosition()
    for _, inst in ipairs(TheSim:FindEntities(x, y, z, base.radius, { "pc_pal_archive" }, { "INLIMBO" })) do
        if inst.components.pal_archive and inst.components.pal_archive.owner == player.userid then return inst.components.pal_archive end
    end
end
function M.SaveSquad(base, player, slot, ids, name)
    if not logistics.CanManage(base, player) or slot ~= 1 and slot ~= 2 and slot ~= 3
        or type(ids) ~= "table" or #ids == 0 or #ids > base:FollowerLimit() then return false, "SQUAD_LIMIT" end
    local archive, seen = nearbyArchive(base, player), {}
    if not archive then return false, "COLLECTION_CHEST_REQUIRED" end
    for _, id in ipairs(ids) do
        if type(id) ~= "string" or seen[id] then return false, "DUPLICATE_PAL" end
        seen[id] = true
        local owned = findOwned(base, player, id)
        local sphere = findInventory(player, function(item)
            local data = item.components.pal_capture and item.components.pal_capture.record
            return data and data.id == id and data.owner == player.userid
        end)
        local stored
        for _, entry in ipairs(archive.entries or {}) do if entry.record and entry.record.id == id and entry.record.owner == player.userid then stored = true end end
        if not owned and not sphere and not stored then return false, "PAL_NOT_AVAILABLE" end
    end
    base.squads[player.userid] = base.squads[player.userid] or {}
    base.squads[player.userid][slot] = { name = type(name) == "string" and name:sub(1, 60) or "预设小队" .. slot, ids = logistics.Copy(ids) }
    return true
end
function M.ApplySquad(base, player, slot)
    if not logistics.CanManage(base, player) or base.squad_busy then return false, "NO_PERMISSION_OR_BUSY" end
    local squad = base.squads[player.userid] and base.squads[player.userid][slot]
    local archive = nearbyArchive(base, player)
    if not squad or not archive or not archive:CanUse(player) or #squad.ids == 0 or #squad.ids > base:FollowerLimit() then return false, "SQUAD_UNAVAILABLE" end
    local cooldown, record = require("palcraft/cooldown"), require("palcraft/record")
    local skills = require("palcraft/pal_skills")
    local staged, outgoing, desired, originals, busy = {}, {}, {}, {}, {}
    local function locked(id)
        for _, lock in pairs(TheWorld.components.pal_society.breeding_locks) do
            for _, parent in ipairs(lock.parents or {}) do if parent == id then return true end end
        end
        return false
    end
    for _, id in ipairs(squad.ids) do
        if desired[id] or locked(id) then return false, "DUPLICATE_OR_NURSERY_LOCKED" end
        desired[id] = true
    end
    for pet in registry.Owned(player.userid) do
        local worker, data = pet.components.pal_worker, pet.components.pal_companion:GetRecord()
        if data and worker and not desired[data.id] and not worker.standby and (worker.followonly or not worker.base) then
            if locked(data.id) or skills.IsDefending(pet) or pet.components.combat.target
                or cooldown.RecallReason(pet.components.pal_companion) then return false, "LEAVE_COMBAT_OR_COOLDOWN_FIRST" end
            if pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then return false, "BRING_TEAM_HOME" end
            local cargo = require("palcraft/recall").Manifest(pet)
            if cargo > 0 then return false, "UNLOAD_CARGO_FIRST" end
            local sphere = require("palcraft/sphere_bag").Find(player, function(item)
                local c = item.components.pal_capture
                return not c._busy and not c._flight and not c.record
                    and c:Matches({ id = data.id, shell_id = data.career.shell_id }, player.userid)
            end)
            if not sphere then return false, "BOUND_SPHERE_REQUIRED" end
            local holder = sphere.components.inventoryitem.owner
            outgoing[#outgoing + 1] = { pet = pet, data = data, sphere = sphere,
                source = holder and (holder.components.container or holder.components.inventory) }
        end
    end
    local spawning = 0
    for _, id in ipairs(squad.ids) do if not registry.Pal(id) then spawning = spawning + 1 end end
    if registry.Count(player.userid) - #outgoing + spawning > require("palcraft/tuning").COMPANION_LIMIT then return false, "COMPANION_LIMIT" end
    base.squad_busy = true
    local batch = {}
    local function cleanup()
        for _,entry in ipairs(batch) do if entry.undo then entry.undo() end end
        for _, row in ipairs(staged) do
            if row.newpet and row.newpet:IsValid() then row.newpet:Remove() end
            if row.newsphere and row.newsphere:IsValid() then row.newsphere:Remove() end
            if row.changed and not row.newsphere then row.capture:SetRecord(row.data) end
        end
        for pet, state in pairs(originals) do
            local worker = pet.components.pal_worker
            if worker.base then worker.base.components.pal_base_terminal.workers[pet] = nil end
            worker.base, worker.followonly, worker.standby = state.base, state.followonly, state.standby
            if state.base then state.base.components.pal_base_terminal.workers[pet] = true end
            if pet._pal_followonly then pet._pal_followonly:set(state.followonly == true) end
            skills.SetPreset(pet, state.preset)
            pet.components.pal_companion:RefreshOwner()
        end
        for _, row in ipairs(outgoing) do
            if row.detached and row.sphere:IsValid() and not row.source:GiveItem(row.sphere) then require("palcraft/items").Drop(row.sphere, player) end
        end
        for c in pairs(busy) do c._busy = nil end
        base.squad_busy = nil
    end
    local taken = 0
    for _, id in ipairs(squad.ids) do
        local pet = registry.Pal(id)
        if pet then
            if pet.components.pal_companion.owner ~= player.userid or pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2
                or skills.IsDefending(pet) or pet.components.combat.target then cleanup() return false, "PAL_UNAVAILABLE" end
            staged[#staged + 1] = { pet = pet }
        else
            local sphere = findInventory(player, function(item)
                local c = item.components.pal_capture
                return c and not c._busy and not c._flight and c.record and c.record.id == id and c.record.owner == player.userid
            end)
            local entry
            if not sphere then
                for _, candidate in ipairs(archive.entries) do
                    if candidate.record.id == id and candidate.record.owner == player.userid and not candidate.locked then entry = candidate break end
                end
            end
            local data = record.Validate(sphere and sphere.components.pal_capture.record or entry and entry.record)
            if not data or cooldown.ReleaseReason(data) then cleanup() return false, "RECORD_OR_RELEASE_COOLDOWN" end
            local row = { data = data, sphere = sphere, entry = entry }
            staged[#staged + 1] = row
            if entry then
                taken = taken + 1
                row.newsphere = SpawnPrefab(entry.prefab)
                row.sphere = row.newsphere
            end
            if not row.sphere or not row.sphere.components.pal_capture then cleanup() return false, "SPHERE_UNAVAILABLE" end
            row.capture = row.sphere.components.pal_capture
            row.capture._busy, busy[row.capture] = true, true
            row.newpet = SpawnPrefab(require("palcraft/species").Get(data.species).prefab)
            if not row.newpet or not row.newpet.components.pal_companion then cleanup() return false, "SPAWN_FAILED" end
            row.newpet.components.pal_worker.standby = true
            local point = player:GetPosition()
            if not require("palcraft/rules").SafeGround(point.x + 2, point.y, point.z) then cleanup() return false, "UNSAFE" end
            row.newpet.Transform:SetPosition(point.x + 2, point.y, point.z)
        end
    end
    if #archive.entries - taken + #outgoing > archive.capacity then cleanup() return false, "ARCHIVE_FULL" end
    -- Detach outgoing empty shells reversibly. Their inventory slots can hold
    -- incoming shells, including a full backpack or a full nine-slot sphere bag.
    local ok, failure = pcall(function()
        for _, row in ipairs(outgoing) do
            if not row.source or row.source:RemoveItem(row.sphere, true) ~= row.sphere then error("BOUND_SPHERE_MOVED") end
            row.detached = true
            local c = row.sphere.components.pal_capture
            c._busy, busy[c] = true, true
        end
        for _, row in ipairs(staged) do
            if row.capture then
                row.data.career.shell_id = require("palcraft/career_data").ID("shell")
                if not row.newpet.components.pal_companion:ApplyRecord(row.data) then error("INVALID_RECORD") end
                row.pet = row.newpet
                row.changed = true
                assert(row.capture:SetRecord(nil, { id = row.data.id, owner = row.data.owner, species = row.data.species,
                    nickname = row.data.nickname, shell_id = row.data.career.shell_id }))
                if row.newsphere then
                    local delivered = false
                    for _, old in ipairs(outgoing) do
                        if not old.reused and old.source:GiveItem(row.newsphere) then old.reused, delivered = true, true break end
                    end
                    if not delivered and not player.components.inventory:GiveItem(row.newsphere) then error("SPHERE_INVENTORY_FULL") end
                end
            end
        end
        local alife = require("palcraft/pal_alife")
        for _,row in ipairs(staged) do
            if row.pet.components.pal_worker.base and not alife.Detach(row.pet,batch) then error("DETACH_FAILED") end
        end
        for _,entry in ipairs(batch) do entry.commit() end
        batch = {}
        for _, row in ipairs(staged) do
            local pet, worker = row.pet, row.pet.components.pal_worker
            if not row.newpet then originals[pet] = { base = worker.base, followonly = worker.followonly,
                standby = worker.standby, preset = skills.ActivePreset(pet) } end
            if worker.base then worker.base.components.pal_base_terminal.workers[pet] = nil end
            worker:CancelJob() worker:ExitRoutine()
            worker.base, worker.followonly, worker.standby, worker.scavenge, worker.quick = nil, true, false, nil, nil
            if pet._pal_followonly then pet._pal_followonly:set(true) end
            pet.components.pal_companion.recall_after = GetTime() + cooldown.AFTER_RELEASE
            pet.components.pal_companion:RefreshOwner()
        end
        -- A squad follows its owner; it is not yet a combat order or a pack resize.
        for _, row in ipairs(staged) do assert(skills.SetPreset(row.pet, "adventure")) end
    end)
    if not ok then cleanup() return false, tostring(failure) end
    -- All fallible allocation and inventory work succeeded before removing any
    -- existing companion or committing collection entries.
    for _, row in ipairs(staged) do
        if row.entry then for i = #archive.entries, 1, -1 do if archive.entries[i] == row.entry then table.remove(archive.entries, i) break end end end
    end
    for _, row in ipairs(outgoing) do
        row.data.release_at = GetTime() + cooldown.AFTER_RECALL
        archive.serial = archive.serial + 1
        archive.entries[#archive.entries + 1] = { id = "case-" .. archive.serial, prefab = row.sphere.prefab, record = row.data }
        row.pet:Remove() row.sphere:Remove()
    end
    for c in pairs(busy) do c._busy = nil end
    base.squad_busy = nil
    base.active_squad = base.active_squad or {} base.active_squad[player.userid] = slot
    return true
end

local function decode(value)
    if type(value) == "table" then return value end
    if type(value) ~= "string" or #value > 4096 then return nil end
    local ok, result = pcall(require("json").decode, value)
    return ok and type(result) == "table" and result or nil
end
local function handle(base, player, op, palid, value)
    if op == "refresh" or op == "bosses" or op == "districts" then return nil end
    if op == "upgrade" then local ok, why = base:Upgrade(player) return ok and "监工台已升级" or why end
    if op:sub(1, 10) == "warehouse_" then return logistics.Handle(base, player, op, palid, value) end
    if op:sub(1, 6) == "route_" then return require("palcraft/work_plan").HandleArea(base, player, op, palid, value) end
    if op == "revive_start" or op == "revive_claim" then return require("palcraft/revival").Handle(base, player, op, palid) end
    if op == "squad_save" then
        local data = decode(value)
        if not data then return "请选择小队成员" end
        local ok, why = M.SaveSquad(base, player, tonumber(palid), data.ids, data.name) return ok and "已保存预设小队" or why
    elseif op == "squad_apply" then local ok, why = M.ApplySquad(base, player, tonumber(palid)) return ok and "已一键整队换阵" or why
    elseif op == "tribute_pack" then
        local box = logistics.Find(base, value)
        local crate, why = world.PackTributeCrate(player, box, palid) return crate and "贡箱已打包，保留底线未动用" or why
    elseif op == "tribute_submit" then
        local crate = findInventory(player, function(item) return item._pal_tribute and item._pal_tribute.id == palid end)
        if not crate then
            for pet in pairs(base.workers) do
                for _, item in pairs(pet.components.inventory and pet.components.inventory.itemslots or {}) do if item._pal_tribute and item._pal_tribute.id == palid then crate = item end end
            end
        end
        local ok, why = world.SubmitTribute(player, crate) return ok and "已兑换特殊球或第一阶基础技能书" or why
    elseif op == "tribute_send" then
        local choice = decode(value)
        local crate = findInventory(player, function(item) return item._pal_tribute and item._pal_tribute.id == palid end)
        local ok, why = world.DispatchTribute(player, crate, choice and registry.Pal(choice.bull), choice and Ents[tonumber(choice.king)])
        return ok and "运输牛已带贡箱出发" or why
    elseif op == "stray_adopt" then
        local s = society()
        local stray = s and s.stray_entities[base.id]
        local sphere = findInventory(player, function(item) local c = item.components.pal_capture return c and not c.record and not c.binding end)
        local ok, why = world.AdoptStray(stray, player, sphere) return ok and "流浪伙伴已和平加入" or why
    elseif op == "stray_greet" then
        local s = society()
        local stray, pet = s and s.stray_entities[base.id], findOwned(base, player, palid)
        return world.MeetStrayWish(stray, player, pet) and "同类伙伴已经打过招呼，可以收留" or "请让同类伙伴靠近流浪宠"
    elseif op == "supply_preview" then base.supply_preview = logistics.SeasonSupply(base, palid, tonumber(value)) return "已计算备货缺口，确认后追加生产"
    elseif op == "supply_confirm" then
        if not logistics.Presets[palid] then return "请选择开荒、过冬或出征预设" end
        logistics.ApplySupply(base, palid, tonumber(value))
        return "已追加生产目标"
    elseif op == "notifications" then return society():SetNotifications(player.userid, palid) and "通知设置已保存" or "无效的通知模式"
    elseif op == "member" then
        if player.userid ~= base.owner then return "只有营地主人能授权成员" end
        return base:SetMember(palid, value == "true") and "成员授权已更新" or "成员无效"
    elseif op == "nursery_authorize" or op == "nursery_begin" or op == "nursery_select" or op == "nursery_recover" then
        local inst = type(palid) == "string" and Ents[tonumber(palid)]
        local nursery = inst and inst.components.pal_nursery
        if not nursery or access.BaseFor(inst, player.userid) ~= base.inst then return "孵化巢不在本营地" end
        local ok, why
        if op == "nursery_begin" then ok, why = nursery:Begin(player)
        elseif op == "nursery_recover" then ok = nursery:RecoverLocked(player, value)
        elseif op == "nursery_select" then ok = nursery:CycleParent(player, tonumber(value))
        else
            local choice = decode(value)
            nursery:Parents()
            if choice and nursery.plan and choice.plan == nursery.revision then
                ok = nursery:AuthorizeParent(player, choice.slot, choice.recipient)
            end
        end
        return ok and "孵化选择已确认" or why or "请由对应亲代主人确认"
    elseif op == "furnace_recipe" then
        local inst = Ents[tonumber(palid)]
        if not inst or not inst.components.pal_furnace or access.BaseFor(inst, player.userid) ~= base.inst
            or value ~= "stone" and value ~= "moon" and value ~= "ancient" and value ~= "ley" and value ~= "auto" then return "请选择本营地熔炉与有效配方" end
        inst.components.pal_furnace.selected_recipe = value ~= "auto" and value or nil
        inst.components.pal_furnace.progress = 0 return "已调整熔炉配方"
    elseif op == "swap_empty_beds" then
        local a, b = registry.Station(palid), registry.Station(value)
        if not a or not b or not a.components.pal_rest or not b.components.pal_rest
            or not access.CanShare(a, player) or not access.CanShare(b, player)
            or next(a.components.pal_rest.sleepers) or next(b.components.pal_rest.sleepers)
            or #b.components.pal_workplace.residents > 0 then return "请另选一口无人入住的空窝" end
        local ap, bp = a:GetPosition(), b:GetPosition()
        a.Transform:SetPosition(bp:Get()) b.Transform:SetPosition(ap:Get())
        base.nextscan = 0 return "已互换空窝"
    end
    local pet = findOwned(base, player, palid)
    if not pet then return "请选择自己在本营地的伙伴" end
    if op == "rename" then
        local name = require("palcraft/place_names").Clean(value)
        if not name then return "请输入有效昵称" end
        local data = pet.components.pal_companion:GetRecord() data.nickname = name
        return pet.components.pal_companion:ApplyRecord(data) and "昵称已更新" or "昵称无效"
    elseif op == "home_assign" then
        local home = registry.Station(value)
        if not home or not home.components.pal_rest or access.BaseFor(home, player.userid) ~= base.inst then return "请选择本营地宠物窝或温泉" end
        local ok, why = home.components.pal_workplace:Assign(pet, false)
        if ok then home.components.pal_rest.resident_species = pet.pal_species.id end
        return ok and "已安排入住" or why
    elseif op == "work_plan" then return require("palcraft/work_plan").Apply(base, player, pet, decode(value) or value)
    elseif op == "continue_work" then return require("palcraft/work_plan").Continue(base, player, pet)
    elseif op == "skill_equip" then
        local choice, skills = decode(value), logistics.Optional("pal_skills")
        if not choice or not skills or not skills.EquipSkill then return "技能服务暂不可用" end
        local ok, why = skills.EquipSkill(pet, choice.slot, choice.skill_id) return ok and "已更换技能" or why
    elseif op == "gear_equip" or op == "skill_learn" then
        local item = findInventory(player, function(candidate) return op == "gear_equip" and candidate.prefab == value or op == "skill_learn" and candidate._pal_skill_book and candidate._pal_skill_book.skill_id == value end)
        local ok, why = require("palcraft/quick").HeldInteract(player, pet, item, true, base.inst) return ok and "已同步伙伴技能与装备" or why
    elseif op == "gear_unequip" then
        local ok, why = pet.components.pal_bond:Unequip(player, nil, base) return ok and "已卸下装备" or why
    elseif op == "mentor_register" then local ok, why = world.RegisterMentor(player.userid, pet, value == "shared") return ok and "师傅已登记" or why
    elseif op == "mentor_remove" then world.RegisterMentor(player.userid, pet, nil) return "已解除师傅登记"
    elseif op == "mentor_pause" then
        local entry = society().mentors[palid] if entry then entry.paused = not entry.paused return entry.paused and "已暂停示范" or "已恢复示范" end
    elseif op == "mentor_teach" then
        local choice = decode(value)
        local mentor = choice and registry.Pal(choice.mentor)
        local ok, why = world.MentorTeach(mentor, pet, choice and choice.skill_id) return ok and "安全示范已记录，三次学会一招" or why
    elseif op == "everstone" then
        local growth = logistics.Optional("pal_growth")
        local ok = growth and growth.SetEverstone and growth.SetEverstone(pet, value == "true") return ok and "外形锁定已更新" or "无法设置不变之石"
    elseif op == "mute_pal" then return society():SetNotifications(player.userid, nil, palid, value == "true") and "单宠通知已更新" or "无法更新通知" end
    return require("palcraft/quick").Handle(player, pet, op, value, base.id)
end
function M.Handle(player, baseid, operation, palid, value)
    local base = M.Authorize(player, baseid)
    if not base then return { closed = true, message = "请靠近有权使用的监工台" } end
    if type(operation) ~= "string" or #operation > 40 or type(palid) ~= "string" or #palid > 128
        or type(value) ~= "string" or #value > 4096 then return M.Snapshot(base, "请求无效，请刷新", player) end
    if (player._pal_w2_next or 0) > GetTime() then return M.Snapshot(base, "操作稍快，请稍后再试", player) end
    player._pal_w2_next = GetTime() + 0.2
    local ok, message, result = pcall(handle, base, player, operation, palid, value)
    local snapshot = M.Snapshot(base, ok and message or "操作未完成，请刷新后重试", player)
    snapshot.result = ok and result or nil
    if not ok then print("[Pal-Craft] management: " .. tostring(message)) end
    return snapshot
end
function M.HandleUI(player, action, request)
    return require("palcraft/ui_actions").Handle(player, action, request)
end
function M.OpenProfile(player, pet, work)
    local baseinst = access.BaseFor(pet, player.userid)
    local snapshot
    if baseinst then snapshot = M.BuildCampSnapshot(baseinst, player)
    else snapshot = { version = 4, id = "field-" .. player.userid, pals = {
        require("palcraft/snapshot").Pal(pet.components.pal_companion:GetRecord(), pet, player) }, stations = {}, level = 1 } end
    return require("palcraft/network").Reply(player, { version = 4, request_id = 0, ok = true,
        open = work and "management" or "profile", focus_pal = pet.components.pal_genetics.id, snapshot = snapshot })
end
return M
