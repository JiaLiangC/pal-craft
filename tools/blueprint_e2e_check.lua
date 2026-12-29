-- Real entities only. Run via dst_e2e.sh, never in a player's persistent world.
assert(TheWorld and TheWorld.ismastersim, "Dedicated master world required")
assert(TheNet:GetServerName() == "PalCraftQA", "Refusing to run outside the PalCraftQA disposable cluster")
TheSim:SetTimeScale(4)
local species = require("palcraft/species")
local record = require("palcraft/record")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local gear = require("palcraft/pal_gear")
local loop = require("palcraft/pal_world_loop")
local items = require("palcraft/items")
local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local society = TheWorld.components.pal_society
local cases, passed, failed, assertions, serial = {}, 0, 0, 0, 0
local entities = {}
-- Console survivors have no network peer. As in camp_soak, only collect
-- packets addressed to these fixtures, without touching real client traffic.
local toClient, toModClient = SendRPCToClient, SendModRPCToClient
local fixtures, delivered = {}, 0
local function capture(send)
    return function(code, target, ...)
        if fixtures[target] then delivered = delivered + 1 return end
        return send(code, target, ...)
    end
end
SendRPCToClient, SendModRPCToClient = capture(toClient), capture(toModClient)
local origin = Vector3(0, 0, 0)
for _, e in pairs(Ents) do
    if e.prefab == "multiplayer_portal" then origin = e:GetPosition() break end
end
-- A flat arena in this throwaway world makes spatial assertions reproducible.
local tx, ty = TheWorld.Map:GetTileCoordsAtPoint(origin:Get())
for x = tx - 30, tx + 30 do
    for y = ty - 30, ty + 30 do TheWorld.Map:SetTile(x, y, WORLD_TILES.GRASS) end
end
local function ok(value, message)
    assertions = assertions + 1
    assert(value, message or ("assertion at line " .. debug.getinfo(2, "l").currentline))
    return value
end
local function eq(actual, expected, message)
    ok(actual == expected, (message or "equality") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
end
local function near(a, b, message) ok(math.abs(a - b) < .001, (message or "numeric equality") .. ": " .. tostring(a) .. " vs " .. tostring(b)) end
local function wait(seconds) coroutine.yield(seconds or .1) end
-- A case can yield and then fail, so its temporary terrain must also be
-- restored by the outer scheduler after it removes any boat and structures.
local terrain = {}
local function setTile(x, z, tile)
    local map = TheWorld.Map
    terrain[#terrain+1] = { x = x, z = z, original = map:GetTile(x, z) }
    map:SetTile(x, z, tile)
end
local function restoreTiles()
    for i = #terrain, 1, -1 do
        local t = terrain[i]
        TheWorld.Map:SetTile(t.x, t.z, t.original)
    end
    terrain = {}
end
local function spawn(id, x, z)
    local inst = ok(SpawnPrefab(id), "SpawnPrefab " .. id)
    entities[#entities + 1] = inst
    inst.Transform:SetPosition(origin.x + (x or 0), 0, origin.z + (z or 0))
    return inst
end
local function give(holder, id, amount, slot)
    local inst = spawn(id)
    if amount and amount > 1 then ok(inst.components.stackable, "stack " .. id):SetStackSize(amount) end
    local c = holder:HasTag("pal_companion") and holder.components.inventory or holder.components.container or holder.components.inventory
    ok(c:GiveItem(inst, slot), "GiveItem " .. id)
    return inst
end
local function player()
    serial = serial + 1
    local p = spawn("wilson")
    p.userid = "KU_palcraft_e2e_" .. serial
    fixtures[p.userid] = true
    p.components.health:SetInvincible(true)
    p.components.hunger:Pause()
    return p
end
local function base(p, level)
    local inst = spawn("pc_dark_terminal")
    inst:PushEvent("onbuilt", { builder = p })
    local b = inst.components.pal_base_terminal
    b.level = level or 1
    b:Sync()
    return inst, b
end
local function built(p, id, x, z)
    local e = spawn(id, x, z)
    e:PushEvent("onbuilt", { builder = p })
    return e
end
local function box(p, x, z, filter)
    local e = built(p, "treasurechest", x, z)
    e.components.pal_storage_owner.auto = true
    e.components.pal_storage_owner.filter = filter or "all"
    return e
end
local function advance(d, level, branch)
    if level >= 5 then
        d.xp, d.level, d.stage = growth.XpThresholds[5], 5, "morphed"
        skills.UnlockDefaults(d)
    end
    d.xp, d.level = growth.XpThresholds[level], level
    if level >= 12 then
        local form = branch and assert(species.Form(d.species, branch)) or species.Get(d.species).forms[1]
        d.stage, d.form, d.rift_affinity = "evolved", form.id, form.faction
        skills.UnlockDefaults(d)
    end
end
local function pet(p, id, level, b, branch, shiny)
    local e = spawn(species.Get(id).prefab, 2)
    local d = ok(record.New(id, p.userid), "new record " .. id)
    if shiny ~= nil then d.shiny = shiny end
    if level and level > 1 then advance(d, level, branch) end
    ok(e.components.pal_companion:ApplyRecord(d), "apply " .. id)
    e.components.pal_companion:RefreshOwner()
    if b then ok(e.components.pal_worker:SetFollowOnly(false, b.inst), "station " .. id) end
    return e
end
local function ball(p, d, name)
    local e = give(p, name or "pc_pal_sphere")
    if d then ok(e.components.pal_capture:SetRecord(d), "fill ball") end
    return e, e.components.pal_capture
end
local function roundtrip(inst)
    local saved = inst:GetSaveRecord()
    ok(saved and saved.prefab == inst.prefab, "GetSaveRecord " .. inst.prefab)
    inst:Remove()
    local restored = ok(SpawnSaveRecord(saved), "SpawnSaveRecord " .. saved.prefab)
    entities[#entities + 1] = restored
    return restored, saved
end
local function roll(value, fn)
    -- Control only RNG, retaining native prefabs, components, storage and physics.
    local random = math.random
    math.random = function(a, b) if b then return a elseif a then return 1 else return value end end
    local result = { pcall(fn) }
    math.random = random
    assert(result[1], result[2])
    return unpack(result, 2)
end
local function progress(p, ids)
    for _, id in ipairs(ids) do ok(loop.RecordBossKill(id, p.userid, {}), "fixture progress " .. id) end
end
local function allprogress(p)
    for _, boss in ipairs(loop.Bosses) do progress(p, { boss.id }) end
    progress(p, { "lunarthrall_plant" })
end
local function test(id, fn) cases[#cases + 1] = { id = id, fn = fn } end
local function subtest(id, fn)
    local success, err = pcall(fn)
    if success then passed = passed + 1 print("E2E_PASS: " .. id)
    else failed = failed + 1 print("E2E_FAIL: " .. id .. " " .. tostring(err)) end
end

test("BASELINE recipes and native TECH", function()
    ok(society, "mod world component")
    local n = 0
    local function recipe(id, tech)
        local tree = ok(TECH[tech], "native TECH." .. tech)
        local r = ok(AllRecipes[id], "AllRecipes." .. id)
        for k, v in pairs(tree) do eq(r.level[k], v, id .. " tech " .. k) end
        for _, part in ipairs(r.ingredients) do ok(Prefabs[part.type], "ingredient " .. part.type) end
        n = n + 1
    end
    for _, id in ipairs(gear.Ordered) do recipe(id, gear.Gear[id].tech) end
    for id, def in pairs(require("palcraft/tuning").SPHERES) do recipe(id, def.tech) end
    for _, def in ipairs(loop.BuildingRecipes) do recipe(def.prefab, def.tech) end
    for id, tech in pairs({ pc_pal_ration = "SCIENCE_ONE", pc_tribute_crate = "SCIENCE_TWO",
        pc_ley_essence = "SCIENCE_TWO", pc_sphere_bag = "SCIENCE_ONE" }) do recipe(id, tech) end
    print("E2E_DETAIL: recipes=" .. n .. " build=" .. tostring(APP_VERSION))
end)

test("T01 capture release day-one pack and retreat", function()
    local p = player()
    local wild = spawn("pigman", 3)
    wild.components.health:SetPercent(.1)
    local sphere, capture = ball(p)
    ok(capture:Throw(p, wild), "real projectile throw")
    sphere.Transform:SetPosition(wild.Transform:GetWorldPosition())
    roll(0, function() capture:Land(false) end)
    ok(not wild:IsValid() and capture.record, "capture succeeded")
    eq(capture.record.level, 1) eq(capture.record.bond, 25)
    local id = capture.record.id
    ok(capture:Release(p), "release")
    local pal = ok(registry.Pal(id), "released pal") entities[#entities + 1] = pal
    ok(pal.components.pal_worker:StartScavenge(), "scavenge")
    local log, berries = spawn("log", 3), spawn("berries", 4)
    local far = spawn("log", 41)
    ok(pal.components.pal_worker:Pickup(log)) ok(pal.components.pal_worker:Pickup(berries))
    eq(items.Count(pal.components.container, "log"), 1)
    eq(items.Count(pal.components.container, "berries"), 1)
    eq(items.Count(pal.components.inventory, "log"), 0)
    require("palcraft/quick").Step(pal, .5)
    ok(not pal.components.pal_worker.job or pal.components.pal_worker.job.target ~= far, "outside ten-tile circle")
    eq(far.components.inventoryitem.owner, nil)
    pal.components.container:Open(p)
    ok(pal.components.container:IsOpenedBy(p), "native accessible container")
    local enemy = spawn("hound", 3)
    p:PushEvent("attacked", { attacker = enemy, damage = 1 })
    ok(pal.components.pal_worker.retreat_until > GetTime(), "scavenger retreats")
    eq(pal.components.combat.target, nil)
end)

test("T02 XP cap branch evolution everstone and rifts", function()
    local p = player()
    local feeder = built(p, "pc_pal_feeder", 2)
    give(feeder, "honey", 40)
    local pal = pet(p, "beefalo")
    pal.entity:SetCanSleep(false)
    wait(.2)
    local g = pal.components.pal_genetics
    for _, source in ipairs({ "time", "contribution", "milestone" }) do growth.AddXp(pal, 999, source) end
    eq(g.growth.xp_today, 120) eq(growth.AddXp(pal, 999, "time"), 0)
    c_skip(1) wait(.5)
    growth.AddXp(pal, 45, "contribution")
    eq(g.growth.level, 5) eq(g.growth.stage, "morphed")
    for _ = 1, 6 do
        c_skip(1) wait(.5)
        for _, source in ipairs({ "time", "contribution", "milestone" }) do growth.AddXp(pal, 999, source) end
        print("E2E_DETAIL: T02 cycle=" .. TheWorld.state.cycles .. " xp=" .. g.growth.xp .. " level=" .. g.growth.level)
    end
    ok(g.growth.level >= 12) eq(g.growth.stage, "morphed") eq(g.growth.form, "base")
    pal.components.pal_bond:Set(80)
    local packed = {}
    local pack = pal.components.container
    for slot, name in ipairs({ "log", "berries", "flint", "twigs" }) do
        local item = spawn(name)
        ok(pack:GiveItem(item, slot), "pack before mode shrink") packed[#packed + 1] = item
    end
    local changed, why = growth.Evolve(pal, "iron_horn_guard", {})
    eq(changed, false, "full pack blocks shrink")
    eq(why, "PACK_FULL")
    eq(g.growth.form, "base")
    for slot, item in ipairs(packed) do eq(pack:GetItemInSlot(slot),item,"blocked evolution preserves pack") end
    for slot = 4, 3, -1 do
        local removed = pack:RemoveItemBySlot(slot)
        eq(removed, packed[slot])
        ok(p.components.inventory:GiveItem(removed),"explicitly unload before evolving")
    end
    ok(growth.Evolve(pal, "iron_horn_guard", {}), "choose second branch")
    eq(g.growth.form, "iron_horn_guard")
    eq(pack:GetNumSlots(), growth.GetStats(pal).pack)
    for slot, item in ipairs(packed) do
        ok(item:IsValid(), "pack shrink preserves items")
        eq(item.components.inventoryitem.owner, slot <= pack:GetNumSlots() and pal or p, "no items dropped")
    end
    local damage, hunger = growth.GetStats(pal).damage, growth.GetStats(pal).hunger
    ok(growth.SetEverstone(pal, true)) near(growth.GetVisualScale(pal), 1)
    near(growth.GetStats(pal).damage, damage) near(growth.GetStats(pal).hunger, hunger)
    for _, row in ipairs({ { "shadow", "horrorfuel", "stalker_atrium" }, { "lunar", "purebrilliance", "alterguardian_phase3" } }) do
        local old = pet(p, "hound", 20)
        local item = give(p, row[2])
        eq(growth.Ascend(old, row[1], item), false, "finale required")
        progress(p, { row[3] })
        ok(growth.Ascend(old, row[1], item), "rift ascent")
        eq(old.components.pal_genetics.growth.rift_affinity, row[1])
        eq(old.components.pal_genetics.growth.level, 20)
    end
end)

test("T03 skills books one-slot gear and rift defense", function()
    local p = player()
    local bi, b = base(p, 5)
    local pal = pet(p, "hound", 20, b)
    eq(skills.LearnFromBook(pal, "pc_skillbook_enlightened_beam"), false, "finale book gate")
    allprogress(p)
    eq(skills.SlotCount(pal), 3)
    local compatible = { flame_combo = pet(p, "frostfirehound", 20),
        ice_shatter = pet(p, "hound", 20, nil, "lunar_wolf"),
        firestorm = pet(p, "hound", 20, nil, "flame_wolf"), enlightened_beam = pal }
    for _, id in ipairs({ "flame_combo", "ice_shatter", "firestorm", "enlightened_beam" }) do
        local book = give(p, "pc_skill_book")
        local def = skills.Books["pc_skillbook_" .. id]
        ok(book:SetSkillBook(id, def.tier, def.bosses_all and def.bosses_all[1] or "e2e"))
        local student = compatible[id]
        local use = require("palcraft/quick").HeldInteract
        if student ~= pal then
            eq(use(p, pal, book), false, "incompatible branch rejects " .. id)
            eq(book.components.inventoryitem.owner, p, "incompatible book stays in inventory")
            eq(skills.Knows(pal, id),false)
        end
        ok(use(p, student, book), "held book " .. id)
        ok(skills.EquipSkill(student, 1, id), "replace skill " .. id)
        eq(student.components.pal_genetics.skills[1],id)
    end
    eq(items.Count(p.components.inventory, "pc_skill_book"), 0, "learning consumed the books")
    ok(skills.EquipSkill(pal, 1, "pack_pounce"), "free known-skill replacement")
    eq(items.Count(p.components.inventory, "pc_skill_book"), 0)
    local bond = pal.components.pal_bond
    local hunger = growth.GetStats(pal).hunger
    for _, id in ipairs({ "pc_fang_badge", "pc_dreadstone_collar", "pc_lunar_collar" }) do
        local item = give(p, id)
        ok(bond:Equip(p, id, item), "native gear " .. id)
        eq(pal.components.pal_genetics.gear, id)
        near(growth.GetStats(pal).hunger, hunger)
        local defense = loop.CheckRiftDefense(bi, { lunar_rift = true })
        if id == "pc_dreadstone_collar" then
            eq(#defense.guards, 1) eq(pal.components.pal_worker.rift_guard, true)
            ok(pal.components.planardefense:GetBaseDefense() >= 10)
        elseif id == "pc_lunar_collar" then
            eq(#defense.acid_protected, 1) ok(pal:HasTag("acidrainimmune"))
            ok(pal.components.planardefense:GetBaseDefense() >= 12)
        end
    end
    ok(bond:Unequip(p)) eq(pal.components.pal_genetics.gear, nil)
    loop.CheckRiftDefense(bi, {}) ok(not pal:HasTag("acidrainimmune"))
end)

test("T04 six districts and real golden logger handoff", function()
    local p = player()
    local bi, b = base(p, 5)
    b.radius = 48
    local logger, bull = pet(p, "pigman", 5, b), pet(p, "beefalo", 5, b)
    local sign = built(p, "pc_pal_workpost", 52)
    local zone = sign.components.pal_workplace
    zone.base = b.id
    local field = box(p, 53)
    local destination = box(p, 2)
    zone.source, zone.destination = logistics.ID(field), logistics.ID(destination)
    ok(zone:Assign(logger, false)) ok(zone:Assign(bull, false))
    bull.components.pal_career.profile.duty_role = "haul"
    bull.components.pal_career.profile.duty_mode = "only"
    zone:SyncHauler(bull.components.pal_career.profile)
    logger.Transform:SetPosition(origin.x + 52, 0, origin.z)
    bull.Transform:SetPosition(origin.x + 52, 0, origin.z)
    give(logger, "log", 6)
    eq(logger.components.pal_worker:Unload(b, field), 6, "field delivery")
    ok(require("palcraft/outpost").Load(b, bull, field), "native bull loading")
    ok(society.duos[p.userid].golden_loggers, "golden loggers recorded")
    local cook = built(p, "cookpot", 2, 4)
    built(p, "icebox", 3, 4)
    box(p, 4, 4, "food") box(p, 5, 4, "fuel") box(p, 6, 4, "ore")
    local furnace = built(p, "pc_pal_furnace", 5, 6)
    built(p, "pc_pal_feeder", -3)
    local spa = built(p, "pc_shadow_spa", -10)
    built(p, "pc_pal_bed", -11, 2) built(p, "pc_pal_bed_improved", -12)
    local hive = built(p, "beebox", 5, -10)
    for i = 1, 4 do spawn("flower", 5 + i, -10) end
    spawn("farm_soil", 5, -12) spawn("farm_soil", 9, -12)
    -- Activity events are the same service entry point used by native work jobs.
    for _, row in ipairs({ { "cooked", cook }, { "apiary", hive }, { "healed", spa },
        { "delivered", bi }, { "smelted", furnace } }) do b:MarkActivity(row[1], row[2], logger) end
    b:Scan()
    local districts = require("palcraft/pal_district").EvaluateBase(bi)
    for _, row in ipairs(districts.districts) do ok(row.active, "district " .. row.id) end
    eq(#districts.active, 6)
end)

test("T05 ten native accelerated days zero upkeep and full-night sleep", function()
    local p = player()
    local _, b = base(p, 5)
    local pal = pet(p, "pigman", 1, b)
    -- A console-spawned player has no renderer visibility bubble. Keep only
    -- this on-screen long-run subject awake; T11 leaves sleeping to the engine.
    pal.entity:SetCanSleep(false)
    local feeder = built(p, "pc_pal_feeder", 2)
    for slot = 1, 6 do give(feeder, "honey", 40, slot) end
    local bed = built(p, "pc_pal_bed", 3)
    built(p, "pc_shadow_spa", 4)
    ok(bed.components.pal_workplace:Assign(pal, false))
    wait(.2)
    local fed = 0
    pal:ListenForEvent("pal_fed", function() fed = fed + 1 end)
    local before = items.Count(feeder.components.container, "honey")
    local clock = TheWorld.net.components.clock
    local day = clock:OnSave().cycles
    local hunger = growth.GetStats(pal).hunger
    for i = 1, 10 do
        local before, elapsed, advance = clock:OnSave(), 0, clock.LongUpdate
        clock.LongUpdate = function(self, dt)
            elapsed = elapsed + dt
            return advance(self, dt)
        end
        local success, why = pcall(c_skip, 1)
        clock.LongUpdate = advance
        assert(success, why)
        wait(.5)
        local after = clock:OnSave()
        print("E2E_DETAIL: T05 cycle", i, before.cycles, after.cycles, elapsed, before.remainingtimeinphase, after.remainingtimeinphase)
        ok(not pal.components.health:IsDead(), "alive segment " .. i)
        ok(pal.components.pal_sanity:CanAct(), "no strike segment " .. i)
        eq(pal.components.pal_companion.owner, p.userid, "no departure")
        for _, source in ipairs({ "time", "contribution", "milestone" }) do growth.AddXp(pal, 999, source) end
        if pal.components.pal_genetics.growth.level >= 12 and pal.components.pal_genetics.growth.stage == "morphed" then
            ok(growth.Evolve(pal, "forest_foreman", {}), "long-run evolution")
        end
        if i == 5 then local item = give(p, "pc_work_gear") ok(pal.components.pal_bond:Equip(p, item.prefab, item)) end
        near(growth.GetStats(pal).hunger, hunger)
        eq(pal.components.pal_upkeep, nil)
    end
    eq(TheWorld.net.components.clock:OnSave().cycles - day, 10, "10 real world cycles")
    ok(fed > 0, "native acceleration really feeds")
    eq(before - items.Count(feeder.components.container, "honey"), fed, "meals equal actual feed events")
    eq(items.Count(p.components.inventory, "pc_maintenance_pack"), 0)
    pal.components.pal_worker:CancelJob()
    pal.components.combat:SetTarget(nil)
    pal.Transform:SetPosition(bed.Transform:GetWorldPosition())
    pal.components.pal_sanity.mood = 0
    pal.components.health:SetPercent(.1)
    TheWorld:PushEvent("ms_setphase", "night") wait(.1)
    ok(bed.components.pal_rest:Claim(pal))
    TheWorld:PushEvent("ms_setphase", "day") wait(.1)
    bed.components.pal_rest:Tick(0)
    ok(pal.components.pal_sanity.mood >= 50, "full-night mood >=50")
    ok(pal.components.health:GetPercent() >= .5, "full-night HP >=50%")
    print("E2E_DETAIL: T05 days=" .. (TheWorld.state.cycles - day) .. " meals=" .. fed)
end)

test("T06 seen-species visitors and zero-sanity peaceful adoption", function()
    local p = player() progress(p, { "alterguardian_phase3" })
    local bi, b = base(p, 3)
    local fire = built(p, "firepit", 3)
    fire.components.fueled:DoDelta(100)
    local d = TheWorld.state.cycles
    local stray, reason = roll(0, function() return loop.TrySpawnStray(bi, d) end)
    eq(stray, false) eq(reason, "NO_SEEN_SPECIES")
    ok(loop.MarkSpeciesSeen(p.userid, "saladmander"))
    -- Clear only the daily random-roll marker; keep the real clock and services.
    society.stray_days[b.id] = nil
    stray = roll(0, function() return loop.TrySpawnStray(bi, d) end)
    ok(stray and stray:IsValid(), "native visitor") entities[#entities + 1] = stray
    eq(stray.prefab, "fruitdragon")
    p.Transform:SetPosition(stray.Transform:GetWorldPosition())
    local dish = give(p, "meatballs")
    ok(loop.MeetStrayWish(stray, p, dish))
    p.components.sanity:SetPercent(0)
    local sphere, c = ball(p, nil, "pc_lunar_sphere")
    roll(.999, function() ok(loop.AdoptStray(stray, p, sphere)) end)
    eq(c.record.species, "saladmander") eq(c.record.bond, 25)
    eq(p.components.sanity.current, 0) ok(not stray:IsValid())
end)

test("T07 native tilled plots and live catch delivery", function()
    local p = player()
    local _, b = base(p, 3)
    local chest = box(p, 3)
    local fisher = pet(p, "otter", 5, b)
    fisher.entity:SetCanSleep(false)
    wait(.15)
    fisher:StopBrain()
    fisher.Transform:SetPosition(origin.x+2,0,origin.z)
    ok(not fisher:IsAsleep(),"worker awake for native Step")
    local worker = fisher.components.pal_worker
    local pond = spawn("pond", 6)
    pond.entity:SetCanSleep(false)
    local rod = give(fisher, "fishingrod")
    worker.work_tool = rod
    b:Scan()
    eq(b:FishStorage("pondfish"), nil, "ordinary chest cannot hold a catch")
    local map = TheWorld.Map
    -- Place both ends of the four-unit handoff inside the boat, rather than
    -- putting a dynamic body exactly on the edge of the platform.
    local bx, bz = map:GetTileCoordsAtPoint(origin.x+24,0,origin.z)
    for x=bx-1,bx+1 do
        for z=bz-1,bz+1 do setTile(x,z,WORLD_TILES.OCEAN_COASTAL) end
    end
    local function deliver()
        local boat = spawn("boat",24)
        local bin = built(p, "fish_box", 26)
        bin.entity:SetCanSleep(false)
        eq(map:GetPlatformAtPoint(bin.Transform:GetWorldPosition()), boat, "bin is aboard the boat")
        bin.components.pal_storage_owner.auto = true
        b:Scan()
        eq(b:FishStorage("pondfish"), bin, "native bin accepts pond fish")
        eq(b:FishStorage("pondeel"), bin, "native bin accepts eels")
        fisher.Physics:Teleport(origin.x+4,0,origin.z)
        local contacts, before = 0,rod.components.finiteuses:GetUses()
        fisher:ListenForEvent("pal_motion_cue",function(_,cue)
            if cue.clip=="fish" and cue.id=="impact" and fisher.AnimState:GetCurrentAnimationFrame()==15 then
                contacts = contacts+1
            end
        end)
        ok(worker:Assign({kind="fish",target=pond,field=true}), "assign native pond")
        ok(worker:Step(.5), "begin rod hold")
        ok(fisher.AnimState:IsCurrentAnimation("fish_wait"),"do not loop the release")
        eq(rod.components.finiteuses:GetUses(),before,"nothing consumed in anticipation")
        for _=1,160 do
            if fisher.sg.currentstate.name ~= "work" then break end
            wait(.1)
        end
        eq(contacts,1,"one catch at contact")
        eq(rod.components.finiteuses:GetUses(),before-1,"one fishing rod use")
        local fish = ok(worker:Cargo(), "real catch")
        ok(fish.persists and logistics.IsLiveFish(fish), "persistent live fish")
        eq(worker:Unload(b,chest),0,"reject chest")
        fisher.Physics:Teleport(origin.x+2,0,origin.z)
        local policy = bin.components.pal_storage_owner
        local job = {kind="deliver",target=bin,alife_path={{x=origin.x+6,z=origin.z}},alife_index=1,alife_direction=1}
        ok(worker:Assign(job),"start delivery")
        ok(worker:Step(5),"first waypoint step: " .. tostring(worker.status) .. " sleeping=" .. tostring(fisher:IsAsleep()))
        eq(worker:Cargo(),fish,"four units from waypoint, 24 from bin")
        fisher.Transform:SetPosition(origin.x+6,0,origin.z)
        ok(worker:Step(5),"continue after waypoint")
        eq(job.alife_path,nil,"waypoints exhausted")
        eq(worker:Cargo(),fish,"still far from bin")
        fisher.components.locomotor:Stop()
        local function attempt()
            local x, y, z = bin.Transform:GetWorldPosition()
            fisher.Physics:Teleport(x-4, y, z)
            eq(map:GetPlatformAtPoint(fisher.Transform:GetWorldPosition()), boat, "worker on receiving boat")
            near(math.sqrt(fisher:GetDistanceSqToInst(bin)), 4, "four-unit final approach")
            ok(worker:Step(.5), "start live delivery contact: " .. tostring(worker.status))
            eq(fisher.sg.currentstate.name, "work", "native delivery began")
            eq(worker:Cargo(), fish, "delivery waits for contact")
            for _=1,60 do
                if fisher.sg.currentstate.name ~= "work" then break end
                wait(.1)
            end
            ok(fisher.sg.currentstate.name ~= "work", "delivery animation completed")
            print("E2E_DETAIL: T07 delivery", policy.auto, worker.status, worker.status_text, math.sqrt(fisher:GetDistanceSqToInst(bin)))
        end
        policy.auto = false
        attempt()
        eq(worker.status_text,logistics.FISH_UNAUTHORIZED,"revoked mid-delivery")
        eq(worker:Cargo(),fish,"revocation retains fish")
        policy.auto,policy.limit = true,1
        local stored = give(bin,"pondfish")
        eq(b:JobFor(fisher),nil,"full bin blocks retry")
        eq(worker.status_text,logistics.FISH_FULL,"capacity hint")
        stored:Remove()
        ok(worker:Assign(b:JobFor(fisher)),"retry after freeing space")
        attempt()
        eq(worker:Cargo(),nil,"four-unit final reach")
        eq(bin.components.container:GetItemInSlot(1),fish,"catch delivered to bin")
        bin:Remove()
        boat:Remove()
    end
    -- The outer case coroutine owns failures; Lua 5.1 cannot yield in pcall.
    deliver()
    restoreTiles()
    local tx, tz = map:GetTileCoordsAtPoint(origin.x-4,0,origin.z)
    local cx, _, cz = map:GetTileCenterPoint(tx,tz)
    setTile(tx,tz,WORLD_TILES.FARMING_SOIL)
    local hole = spawn("farm_soil",cx-origin.x-1,cz-origin.z)
    give(chest,"seeds",5)
    local planter = pet(p,"grassgekko",5,b).components.pal_worker
    b:Scan()
    ok(planter:Assign({kind="plant",target=hole}),"assign hole")
    ok(planter:Complete(),"plant native tilled hole")
    local crop = spawn("farm_plant_carrot",cx-origin.x+1,cz-origin.z)
    crop.components.growable:SetStage(5)
    eq(map:GetTileAtPoint(crop.Transform:GetWorldPosition()),WORLD_TILES.FARMING_SOIL,"crop on tilled tile")
    ok(worker:Assign({kind="harvest",target=crop}),"assign crop")
    ok(worker:Complete(),"harvest mature carrot")
    restoreTiles()
end)

test("T07 four seasons physical supplies and protected reserve", function()
    local p = player()
    local _, b = base(p, 3)
    local chest = box(p, 3)
    give(chest, "log", 40)
    local policy = chest.components.pal_storage_owner
    policy.reserve = 30
    local current = TheWorld.state.cycles + 1
    b.ledger = {}
    for day = current - 1, current - 3, -1 do
        b.ledger[#b.ledger + 1] = { day = day, complete = true, observed_from_start = true, used = { log = 5 }, received = {} }
    end
    local carrier = pet(p, "beefalo", 5, b)
    give(carrier, "log", 40)
    local chef = pet(p, "firehound", 5, b)
    local pot = built(p, "cookpot", 2)
    local furnace = built(p, "pc_pal_furnace", 3)
    give(chest, "smallmeat", 1) give(chest, "berries", 3)
    give(chest, "rocks", 3) give(chest, "charcoal", 1)
    b:Scan()
    local seen = {}
    TheWorld:PushEvent("ms_setseason", "autumn") wait(.1)
    for _ = 1, 4 do
        local previous = TheWorld.state.season
        repeat TheWorld:PushEvent("ms_advanceseason") wait(.1) until TheWorld.state.season ~= previous
        seen[TheWorld.state.season] = true
        eq(logistics.Available(b, chest, "log"), 10)
        local supplies = logistics.SeasonSupply(b, "pioneer", 3)
        for _, row in ipairs(supplies.items) do
            if row.prefab == "log" then eq(row.available, 10) near(row.days, 2, "physical stock only") end
        end
        eq(logistics.Extract({ { inst = chest, component = chest.components.container, base = b } }, { log = 11 }), nil)
        eq(loop.PackTributeCrate(p, chest, "timber"), false, "tribute respects floor")
        eq(items.Count(chest.components.container, "log"), 40)
        eq(require("palcraft/field_skills").Cook(chef, pot, 100), false, "cooking respects floor")
        eq(furnace.components.pal_furnace:Work(100, chef), false, "smelting respects floor")
        eq(items.Count(chest.components.container, "smallmeat"), 1)
        eq(items.Count(chest.components.container, "berries"), 3)
    end
    for _, season in ipairs({ "autumn", "winter", "spring", "summer" }) do ok(seen[season], "season " .. season) end
end)

test("T08 shared locked breeding ten-attempt pity rainbow and revival", function()
    local p, q = player(), player()
    local _, b = base(p, 3) b:SetMember(q.userid, true)
    local function nursery(rainbow)
        local inst = built(p, "pc_flesh_nursery", 2)
        local a = record.New("firehound", p.userid)
        local d = record.New("icehound", q.userid)
        a.abilities, d.abilities = { "swift_foot", "glutton" }, { "sturdy", "healer" }
        local aa, bb = spawn("pc_pal_sphere"), spawn("pc_pal_sphere")
        ok(aa.components.pal_capture:SetRecord(a)) ok(bb.components.pal_capture:SetRecord(d))
        ok(inst.components.container:GiveItem(aa, 1)) ok(inst.components.container:GiveItem(bb, 2))
        give(inst, "royal_jelly", 1, 3)
        if rainbow then give(inst, "opalpreciousgem", 1, 4) end
        local n = inst.components.pal_nursery
        n.selection = { { id = a.id, ability = "glutton" }, { id = d.id, ability = "healer" } }
        eq(n:Begin(p), false, "both approvals required")
        ok(n:AuthorizeParent(p, 1, p.userid)) ok(n:AuthorizeParent(q, 2, p.userid))
        roll(.99, function() ok(n:Begin(p), "authorized hatch") end)
        eq(n.offspring.abilities[1], "glutton") eq(n.offspring.abilities[2], "healer")
        return inst, n
    end
    for i = 1, 10 do
        local inst, n = nursery(false)
        eq(n.offspring.species == "frostfirehound", i == 10, "pity " .. i)
        local data = logistics.Copy(n.offspring)
        local restored = roundtrip(inst)
        wait(.1)
        eq(DataDumper(restored.components.pal_nursery.offspring, nil, true), DataDumper(data, nil, true), "locked offspring save")
        eq(restored.components.container.canbeopened, false)
        restored:Remove()
    end
    local _, n = nursery(true) eq(n.offspring.species, "frostfirehound")
    local sphere, capture = ball(p, record.New("hound", p.userid))
    ok(capture:Release(p))
    local pal = ok(registry.Pal(capture.binding.id)) entities[#entities + 1] = pal
    local grown = pal.components.pal_companion:GetRecord()
    advance(grown, 20, "pack_leader")
    grown.medals = { "dragonfly", "deerclops" }
    eq(#grown.skills,3,"three genuine growth unlocks before death")
    ok(pal.components.pal_companion:ApplyRecord(grown))
    give(p, "pc_fang_badge") ok(pal.components.pal_bond:Equip(p, "pc_fang_badge"))
    give(pal, "log", 2)
    pal.components.health:Kill()
    local id = grown.id
    local lost = ok(society.revivals[id], "native death revival record")
    eq(lost.record.level, 20) eq(lost.record.gear, nil)
    local drops = {}
    for _, e in pairs(Ents) do
        if e.components.inventoryitem and not e.components.inventoryitem.owner and e:GetDistanceSqToInst(pal) < 100 then drops[e.prefab] = true end
    end
    ok(drops.pc_fang_badge and drops.log, "gear and cargo dropped")
    pal:Remove()
    give(p, "nightmarefuel", 4)
    require("palcraft/revival").Handle(b, p, "revive_start", id)
    ok(lost.deadline, "revival paid")
    -- Expire the real persisted countdown using the native scheduler clock.
    local remaining = lost.deadline - GetTime()
    LongUpdate(remaining + 1)
    TheSim:SetTimeScale(32)
    wait(remaining + 1)
    TheSim:SetTimeScale(4)
    require("palcraft/revival").Handle(b, p, "revive_claim", id)
    ok(capture.record, "original shell reclaimed")
    eq(capture.record.level, 20) eq(capture.record.form, "pack_leader")
    eq(#capture.record.skills, 3) eq(#capture.record.medals, 2) near(capture.record.health, .5)
    for _, key in ipairs({ "id", "species", "xp", "level", "stage", "form", "abilities", "skills", "learned_skills", "medals" }) do
        eq(DataDumper(capture.record[key], nil, true), DataDumper(grown[key], nil, true), "revival preserves " .. key)
    end
    eq(society.revivals[id], nil)
end)

test("T09 camp upgrades orders three squads and atomic limit rollback", function()
    local p = player() allprogress(p)
    local _, b = base(p)
    p.components.builder.accessible_tech_trees.SCIENCE = 2
    p.components.builder.accessible_tech_trees.MAGIC = 3
    for level, limit in ipairs({ 1, 1, 2, 3, 3 }) do
        eq(b:FollowerLimit(), limit, "level " .. level)
        local crew = {}
        for n = 1, limit + 1 do
            local candidate = pet(p, "hound", 1, b)
            crew[#crew + 1] = candidate
            local joined, reason = candidate.components.pal_worker:SetFollowOnly(true)
            eq(joined, n <= limit, "enforced followers at level " .. level)
            if n > limit then eq(reason, "FOLLOWER_LIMIT") end
        end
        eq(registry.CountFollowing(p.userid), limit)
        for _, candidate in ipairs(crew) do candidate:Remove() end
        if level < 5 then
            local quote = b:UpgradeQuote(p.userid)
            for id, n in pairs(quote.materials) do give(p, id, n) end
            for id, n in pairs(quote.alternatives and quote.alternatives[1] or {}) do give(p, id, n) end
            ok(b:Upgrade(p), "native upgrade " .. level)
        end
    end
    local a = built(p, "pc_pal_archive", 2).components.pal_archive
    local teams = {}
    for slot = 1, 3 do
        teams[slot] = {}
        for _, kind in ipairs({ "hound", "rocky", "bee" }) do
            local d = record.New(kind, p.userid)
            local sphere = ball(p, d)
            ok(a:Act(p, "deposit", d.id)) teams[slot][#teams[slot] + 1] = d.id
            ok(not sphere:IsValid())
        end
    end
    for slot = 1, 3 do ok(a:Act(p, "squad_save", { slot = slot, members = teams[slot] })) end
    for slot = 1, 3 do
        ok(a:Act(p, "squad_swap", { slot = slot }), "swap slot " .. slot)
        for _, id in ipairs(teams[slot]) do
            local live = ok(registry.Pal(id)) entities[#entities + 1] = live
            skills.SetMode(live, "combat")
        end
        eq(registry.CountFollowing(p.userid), 3)
        if slot > 1 then
            for _, id in ipairs(teams[slot - 1]) do ok(not registry.Pal(id), "outgoing removed atomically") end
        end
        eq(#a.entries, 6, "outgoing trio stored exactly once")
        wait(8.1)
    end
    local active = registry.Pal(teams[3][1])
    local combat = require("palcraft/pal_combat")
    local field = require("palcraft/field_order")
    skills.SetMode(active, "combat")
    local target = spawn("hound", 3)
    for _, order in ipairs({ "protect", "hold", "focus", "retreat" }) do
        local point = order == "hold" and { x = origin.x + 2, z = origin.z } or order == "focus" and target or nil
        ok(field.Apply(p, order, point), "V order " .. order)
    end
    ok(combat.ApplyOrder(p.userid, "cautious", true)) eq(active.components.pal_genetics.career.cautious, true)
    active.components.combat:SetTarget(nil) target:Remove()
    wait(10.1)
    for _, id in ipairs(teams[3]) do
        local candidate = registry.Pal(id)
        candidate.components.combat:SetTarget(nil)
        ok(candidate.components.pal_worker:SetFollowOnly(false, b.inst))
    end
    local tuning = require("palcraft/tuning")
    local before = tuning.COMPANION_LIMIT
    tuning.COMPANION_LIMIT = registry.Count(p.userid)
    local extra = record.New("rabbit", p.userid)
    ball(p, extra)
    ok(a:Act(p, "deposit", extra.id))
    ok(a:Act(p, "squad_save", { slot = 1, members = { teams[3][1], extra.id } }))
    local success, reason = a:Act(p, "squad_swap", { slot = 1 })
    tuning.COMPANION_LIMIT = before
    eq(success, false) eq(reason, "COMPANION_LIMIT")
    eq(registry.Pal(teams[3][1]), active) ok(not registry.Pal(extra.id))
    eq(active.components.pal_worker.base, b.inst, "limit rollback preserves assignment")
end)

test("T10 tribute real boss deaths recipe gates player save and mixed balls", function()
    local p = player()
    local _, b = base(p)
    local builder = p.components.builder
    builder.freebuildmode = true
    for _, id in ipairs({ "pc_dragon_collar", "pc_dreadstone_collar", "pc_lunar_collar", "pc_void_sphere", "pc_lunar_sphere",
        "pc_flesh_nursery", "pc_pal_archive", "pc_pal_vein" }) do
        eq(builder:CanBuild(id), false, "CanBuild gate " .. id)
        eq(builder:DoBuild(id, p:GetPosition()), false, "DoBuild gate " .. id)
    end
    local hero = pet(p, "hound", 20)
    for _, id in ipairs({ "pc_dragon_collar", "pc_dreadstone_collar", "pc_lunar_collar" }) do
        local item = give(p, id)
        eq(hero.components.pal_bond:Equip(p, id, item), false, "equip gate " .. id)
        ok(item:IsValid())
    end
    for _, id in ipairs({ "deerclops", "dragonfly", "klaus", "stalker_atrium", "alterguardian_phase3" }) do
        local boss = spawn(id, 5)
        hero._pal_boss_target = boss
        boss._pal_last_player = p.userid
        if boss.components.health:IsInvincible() then boss.components.health:SetInvincible(false) end
        boss.components.health:Kill()
        ok(loop.HasDefeated(p.userid, id), "native death progress " .. id)
        local found = false
        for _, medal in ipairs(hero.components.pal_genetics.medals) do if medal == id then found = true end end
        ok(found, "medal " .. id)
        if id == "klaus" then
            local book
            for _, e in pairs(Ents) do if e.prefab == "pc_skill_book" and e._pal_skill_book and e._pal_skill_book.source == "klaus" then book = e break end end
            eq(ok(book, "Klaus book")._pal_skill_book.skill_id, "agile_escape")
        end
        boss:Remove()
    end
    local data = p:GetSaveRecord()
    ok(data.data.pc_boss_progress.bosses.stalker_atrium)
    local migrated = ok(SpawnSaveRecord(data)) entities[#entities + 1] = migrated
    migrated.userid = "KU_palcraft_e2e_migrated"
    society.boss_personal[migrated.userid] = nil
    ok(require("palcraft/boss_progress").Sync(migrated).stalker_atrium, "player shard authority")
    migrated:Remove()
    eq(require("palcraft/bond_install").CanCraft(p, "pc_dragon_collar"), true)
    local filled, c = ball(p, record.New("pigman", p.userid))
    local empty = ball(p)
    builder.freebuildmode = false
    give(p, "berries", 2) give(p, "honey", 1)
    builder:UnlockRecipe("pc_bait_sphere")
    ok(builder:CanBuild("pc_bait_sphere"), "mixed balls build")
    ok(builder:DoBuild("pc_bait_sphere"), "native recipe consume")
    ok(filled:IsValid() and c.record, "filled companion shell preserved")
    ok(not empty:IsValid(), "only empty shell consumed")
    b.level = 2
    local king = spawn("pigking", 5)
    local chest = box(p, 2)
    for category, def in pairs(loop.TributeCategories) do
        for id, n in pairs(def.cost) do give(chest, id, n) end
        local crate = ok(loop.PackTributeCrate(p, chest, category), "pack " .. category)
        local accepted, reward = loop.SubmitTribute(p, crate)
        ok(accepted, "submit " .. category) ok(reward ~= "goldnugget")
        ok(reward == "pc_skill_book" or reward == "pc_bait_sphere" or reward == "pc_night_sphere" or reward == "pc_heavy_sphere", "strict first-tier tribute whitelist")
        eq(loop.PackTributeCrate(p, chest, category), false, "category weekly cap")
    end
    eq(loop.GetTributeWeek(p.userid).count, 3)
    for _, item in pairs(p.components.inventory.itemslots) do
        if item._pal_skill_book and item._pal_skill_book.source == "tribute" then eq(item._pal_skill_book.tier, 1) end
    end
    ok(king:IsValid())
end)

test("T11 explicit half-day conservative atomic settlement", function()
    local previous_failures = failed
    local off = require("palcraft/pal_offscreen")
    local p = player()
    local bi, b = base(p, 3)
    local miner = pet(p, "rocky", 5, b)
    miner:StopBrain()
    local dest, food = box(p, 3), box(p, 4)
    give(food, "pc_pal_ration", 40)
    local w = miner.components.pal_worker
    w.plan, w.route_open, w.productive_role = { role = "mine", destination = logistics.ID(dest) }, true, "mine"
    for i = 1, 8 do spawn("rock1", 6 + i) end
    b:Scan()
    eq(#b:BuildOffscreenRoutes(),0,"ordinary rocks need an assigned mining area")
    local function miningZone(owner,camp,collector)
        local sign = built(owner,"pc_pal_workpost",10)
        local zone = sign.components.pal_workplace
        zone.base = camp.id
        ok(zone:Assign(collector,false),"bind protected mine")
        collector.components.pal_worker.plan.area = zone.id
        ok(logistics.Zone(camp,collector)==zone,"assigned mine is valid")
    end
    miningZone(p,b,miner)
    b:Scan()
    local routes = b:BuildOffscreenRoutes() ok(#routes > 0, "native generated routes")
    local day = TheWorld.state.cycles
    for _, route in ipairs(routes) do
        b.route_history[route.id] = {}
        for d = day - 3, day - 1 do table.insert(b.route_history[route.id], { day = d, complete = true, received = 12 }) end
    end
    p.Transform:SetPosition(origin.x + 110, 0, origin.z + 110)
    wait(2)
    print("E2E_DETAIL: T11 sleeping=" .. tostring(bi:IsAsleep()))
    ok(bi:IsAsleep(), "native EntitySleep")
    -- Live EntitySleep now drives A-Life. Exercise the separate conservative
    -- batch API explicitly; T13 verifies live virtualization and materialization.
    ok(off.EnterSleep(bi, GetTime()), "explicit conservative batch entry")
    ok(b.offscreen, "batch transaction entered settlement")
    near(b.offscreen.routes[1].sleep_rate, 12 * .85)
    local old = items.Count(dest.components.container, "rocks")
    LongUpdate(240)
    eq(b.offscreen.halves, 1, "native LongUpdate half day")
    eq(items.Count(dest.components.container, "rocks"), old, "pending stays off inventory")
    eq(b.offscreen.materials.pc_pal_ration, 1, "one meal per worker")
    p.Transform:SetPosition(origin:Get())
    -- Console players have no native client interest area to wake structures.
    -- Exercise the same production wake entry point with real pending cargo.
    bi:OnEntityWake()
    eq(b.offscreen, nil, "production OnEntityWake committed")
    ok(items.Count(dest.components.container, "rocks") > old, "real rock loot committed")
    eq(items.Count(food.components.container, "pc_pal_ration"), 39)
    eq(off.WakeAndCommit(bi, GetTime()), false, "no replay")
    local function scene(relay, mixed)
        local owner = player()
        local terminal, camp = base(owner, 3)
        camp.radius = 48
        local collector = pet(owner, "rocky", 5, camp)
        collector:StopBrain()
        local output, meals = box(owner, 3), box(owner, 4)
        give(meals, "pc_pal_ration", 40)
        local worker = collector.components.pal_worker
        worker.plan = { role = "mine", destination = logistics.ID(output) }
        worker.route_open = true
        local field, bull
        if relay then
            local sign = built(owner, "pc_pal_workpost", 52)
            local zone = sign.components.pal_workplace zone.base = camp.id
            field = box(owner, 53)
            field.components.pal_storage_owner.reserve, field.components.pal_storage_owner.limit = 5, 8
            zone.source, zone.destination = logistics.ID(field), logistics.ID(output)
            bull = pet(owner, "beefalo", 5, camp) bull:StopBrain()
            bull.components.pal_career.profile.duty_role, bull.components.pal_career.profile.duty_mode = "haul", "only"
            ok(zone:Assign(collector, false)) ok(zone:Assign(bull, false))
            zone:SyncHauler(bull.components.pal_career.profile)
            collector.Transform:SetPosition(origin.x + 52, 0, origin.z)
            bull.Transform:SetPosition(origin.x + 52, 0, origin.z)
        else
            miningZone(owner,camp,collector)
        end
        for i = 1, 8 do spawn("rock1", (relay and 54 or 6) + i) end
        if mixed then spawn("rock_moon", 10) end
        camp:Scan()
        for _, route in ipairs(camp:BuildOffscreenRoutes()) do
            local history = {}
            for d = TheWorld.state.cycles - 3, TheWorld.state.cycles - 1 do history[#history + 1] = { day = d, complete = true, received = 12 } end
            camp.route_history[route.id] = history
        end
        for _, player_inst in ipairs(AllPlayers) do player_inst.Transform:SetPosition(origin.x + 170, 0, origin.z) end
        ok(off.EnterSleep(terminal, GetTime()), "prepared native routes")
        return terminal, camp, output, meals, field, bull
    end
    subtest("T11/reserve-floor", function()
        local terminal, camp, output, meals = scene()
        meals.components.pal_storage_owner.reserve = 40
        off.TickOffscreen(terminal, 240)
        eq(camp.offscreen.stopped, true)
        off.WakeAndCommit(terminal, GetTime())
        eq(items.Count(meals.components.container, "pc_pal_ration"), 40)
        eq(items.Count(output.components.container, "rocks"), 0)
    end)
    subtest("T11/depot-capacity", function()
        local terminal, camp, output, meals = scene()
        output.components.pal_storage_owner.limit = 1
        off.TickOffscreen(terminal, 240)
        eq(camp.offscreen.stopped, true)
        off.WakeAndCommit(terminal, GetTime())
        eq(items.Count(meals.components.container, "pc_pal_ration"), 40)
        eq(items.Count(output.components.container, "rocks"), 0)
    end)
    subtest("T11/multiple-routes-deduplicate-meal", function()
        local terminal, camp, output, meals = scene(false, true)
        ok(#camp.offscreen.routes >= 2, "two real resource groups")
        ok(off.TickOffscreen(terminal, 240))
        eq(camp.offscreen.materials.pc_pal_ration, 1)
        ok(off.WakeAndCommit(terminal, GetTime()))
        eq(items.Count(meals.components.container, "pc_pal_ration"), 39)
        ok(items.Count(output.components.container, "rocks") > 0)
        ok(items.Count(output.components.container, "moonrocknugget") > 0)
    end)
    subtest("T11/relay-max-minus-min-and-absent-hauler-rollback", function()
        local terminal, camp, output, meals, field, bull = scene(true)
        ok(off.TickOffscreen(terminal, 240))
        local total = 0 for _, n in pairs(camp.offscreen.pending) do total = total + n end
        ok(total > 0 and total <= 3, "relay max8-min5")
        eq(camp.offscreen.materials.pc_pal_ration, 2, "collector and bull meals")
        bull.components.pal_worker.standby = true
        eq(off.WakeAndCommit(terminal, GetTime()), false)
        eq(items.Count(meals.components.container, "pc_pal_ration"), 40)
        eq(items.Count(output.components.container, "rocks"), 0)
        eq(items.Count(field.components.container, "rocks"), 0)
    end)
    eq(failed, previous_failures, "all T11 safeguards")
end)

test("T12 inventory all species animations saves balls gear buildings", function()
    local router = require("palcraft/animations")
    local native = require("palcraft/native_rig")
    local catalog = require("palcraft/motion_catalog")
    -- Both families keep their native builds throughout the attack.
    local bases = {beefalo="beefalo_build", hound="hound_ocean", firehound="hound_red", icehound="hound_ice", frostfirehound="hound"}
    local shinyTints = {beefalo={.70,.84,1,1}, hound={.78,.65,.83,1}, firehound={.84,.70,.48,1},
        icehound={.71,.65,.84,1}, frostfirehound={.67,.75,.83,1}}
    local aliases = {caravan_leader="caravan", iron_horn_guard="iron", pack_leader="alpha",
        hearth_chef="chef", frost_inspector="warden"}
    local function checkSkin(pal, id, variant)
        local shiny = variant == "shiny"
        local branch = variant ~= "base" and not shiny
        local stage, form = branch and "evolved" or "stage1", branch and variant or "base"
        local style = ok(pal._pc_appearance, id .. " missing appearance")
        local saved = ok(pal.components.pal_companion:GetRecord())
        eq(pal.pal_species.id, id) eq(saved.species, id)
        eq(saved.stage, stage) eq(saved.form, form) eq(saved.shiny, shiny)
        eq(style.stage, stage) eq(style.form, form) eq(style.shiny, shiny) eq(style.everstone, false)
        eq(pal._pal_stage:value(), stage) eq(pal._pal_form:value(), form) eq(pal._pal_shiny:value(), shiny)
        local rig = native.Data[id]
        local suffix = branch and "_" .. (bases[id] and aliases[variant] or variant) or shiny and not bases[id] and "_shiny" or ""
        local painted = "pc_buddy_" .. id .. (branch and "_" .. variant or shiny and not bases[id] and "_shiny" or "")
        local skin = (bases[id] or rig) and "pc_" .. id .. suffix .. "_skin" or nil
        if id == "beefalo" then
            skin = form == "iron_horn_guard" and "pc_iron" or form == "caravan_leader" and "pc_gilt" or "pc_leaf"
        end
        local build = bases[id] or skin or painted
        if rig then
            local declared = rig.skin
            if branch then declared = rig.forms[variant] elseif shiny then declared = rig.shiny end
            eq(declared, skin, id .. " missing dedicated skin " .. variant)
        elseif not bases[id] then
            eq(pal._pc_painted, true, id .. " shipped painted presentation")
            eq(pal._pc_rig_bank, painted, id .. " painted bank")
            eq(pal._pc_rig_build, painted, id .. " painted build")
        end
        eq(style.build, build, id .. " regular build")
        eq(style.painted, painted, id .. " authored fallback")
        eq(pal.AnimState:GetBuild(), require("palcraft/companion_outfit").Base(id, build), id .. " mounted build")
        eq(pal._pc_native_skin, skin, id .. " mounted skin")
        local tint = shiny and shinyTints[id] or {1,1,1,1}
        for i=1,4 do near(style.skin[i], tint[i], id .. " tint " .. variant) end
        return build, skin, painted
    end
    local function checkTracks(pal, id, variant)
        local build, skin, painted = checkSkin(pal, id, variant)
        local mounted = require("palcraft/companion_outfit").Base(id, build)
        local anim, spec = pal.AnimState, catalog[id]
        local function play(name, frames, fps)
            anim:PlayAnimation(name, false)
            ok(anim:IsCurrentAnimation(name), id .. " missing " .. name)
            near(anim:GetCurrentAnimationLength(), frames/fps, id .. " duration " .. name)
        end
        for name, entry in pairs(spec) do
            if type(entry) == "table" and name ~= "signature" then
                local action = name
                if id == "butterfly" and (name == "attack" or name == "cast" or name == "guard") then action = "idle" end
                if spec.signature and spec.signature.clip == name then
                    local authorized = spec.signature.banks and spec.signature.banks[painted]
                        or not spec.signature.banks and spec.signature.bank == painted
                    if id == "pigman" or not authorized then action = "cast" end
                end
                eq(router.Action(pal, name), action, id .. " route " .. name)
                local clip = router.Clip(pal, name)
                local rig = native.Data[id]
                local inserts = rig and rig.inserts and rig.inserts[build=="pc_pigman_shiny_skin" and rig.skin or build]
                local insert = inserts and inserts[action]
                local moon = id == "pigman" and variant == "moon_pig"
                local regular = insert or moon and rig.moon_clips[action] or rig and rig.clips[action]
                local performance = id ~= "beefalo" and action:sub(1,4) == "sig_"
                local custom = performance or not bases[id] and not regular
                local source = performance and "performance" or insert and "insert" or custom and "painted" or "native"
                local route = router.Route(pal,name)
                eq(route.source,source,id .. " playback source " .. name)
                eq(route.fallback,source=="painted" and "painted" or nil,id .. " playback fallback " .. name)
                if id == "pigman" and (action == "chop" or action == "work") then
                    eq(route.level,"L1") eq(route.source,"native")
                    eq(route.name, moon and "were_atk" or "atk") eq(route.bank,"pigman")
                    eq(route.insert,nil) eq(route.facings,4) eq(route.build,build)
                    eq(mounted, moon and "werepig_build" or "pig_build")
                    eq(clip.frames,32) eq(clip.fps,30) eq(clip.impact,moon and 17 or 13)
                    eq(clip.preframes or 0, moon and 15 or 0)
                    eq(clip.postframes or 0, moon and 10 or 0)
                    if moon then eq(clip.pre,"were_atk_pre") eq(clip.post,"were_atk_pst") end
                elseif id == "bee" and (action == "cast" or action == "guard") then
                    eq(route.level,"L1") eq(route.source,"native") eq(route.facings,4)
                    eq(route.name, action == "cast" and "atk" or "evade")
                    eq(route.contact,12) eq(route.visual_contact,action == "cast" and 15 or 10)
                end
                if not clip then
                    -- A noncombatant's idle fallback is not an attack timeline.
                    ok(id == "butterfly" and action == "idle" and name == "attack")
                    local physical = router.Prepare(pal,name)
                    eq(physical,"idle") anim:PlayAnimation(physical,true)
                    ok(anim:IsCurrentAnimation(physical) and anim:GetCurrentAnimationLength() > 0)
                else
                    local pre, fps = clip.preframes or 0, clip.fps or 30
                    local coreframes = clip.frames - pre - (clip.postframes or 0)
                    for facing = 0, 7 do
                        pal.Transform:SetRotation(facing*45)
                        local physical = router.Prepare(pal, name, clip.pre)
                        if regular or custom then eq(physical, regular and regular.name or action, id .. " physical clip") end
                        eq(anim:GetBuild(), custom and painted or mounted, id .. " playing build " .. name)
                        eq(pal._pc_native_skin, not custom and skin or nil, id .. " playing skin " .. name)
                        if id == "pigman" and (action == "chop" or action == "work") then
                            eq(pal._pc_insert,nil)
                            eq(pal._pc_outfit.parts.swap_hat, moon and "pc_lunar_crest" or
                                skin=="pc_pigman_forest_foreman_skin" and "pc_foreman_mane" or "pc_ear_knot")
                            eq(pal._pc_outfit.parts.swap_object,nil)
                        end
                        if insert then
                            eq(pal._pc_insert,insert) eq(router.Facings(pal),2)
                            eq(pal._pc_insert_net:value(),true)
                        end
                        if clip.pre then play(clip.pre, pre, fps) end
                        play(physical, coreframes, fps)
                        if clip.impact then
                            local contact = clip.impact-pre
                            ok(contact >= 0 and contact < coreframes, id .. " invalid contact " .. name)
                            anim:SetFrame(contact)
                            eq(anim:GetCurrentAnimationFrame(),contact,id .. " contact " .. name)
                        end
                        if clip.post and clip.postframes then play(clip.post, clip.postframes, fps) end
                        if insert then
                            router.Restore(pal)
                            eq(pal._pc_insert,nil) eq(pal._pc_insert_net:value(),false)
                            eq(router.Facings(pal),rig.facings)
                            ok(anim:IsCurrentAnimation(route.recover)) eq(anim:GetBuild(),mounted)
                        end
                    end
                end
            end
        end
        router.Prepare(pal, "idle")
        eq(anim:GetBuild(), mounted, id .. " restore build")
        eq(pal._pc_native_skin, skin, id .. " restore skin")
    end
    local previous_failures = failed
    local p = player() allprogress(p)
    base(p, 5)
    eq(#species.Ordered, 27) eq(#gear.Ordered, 14)
    for _, id in ipairs(species.Ordered) do
        subtest("T12/species/" .. id, function()
            local pal = pet(p, id, 1, nil, nil, false)
            pal:StopBrain()
            checkTracks(pal,id,"base")
            for _, state in ipairs({ "idle", "walk", "run", "work", "attack", "hit", "sleep", "wake", "death" }) do
                for facing = 0, 7 do
                    pal.Transform:SetRotation(facing * 45)
                    pal.sg:GoToState(state)
                    ok(pal.AnimState:GetCurrentAnimationLength() > 0, id .. " state=" .. state .. " facing=" .. facing)
                end
            end
            pal = roundtrip(pal)
            ok(pal.components.pal_companion:GetRecord(), "species roundtrip " .. id)
            pal:Remove()
        end)
    end
    for _, id in ipairs(species.Ordered) do
        local variants = { "shiny" }
        for _, form in ipairs(species.Get(id).forms) do variants[#variants + 1] = form.id end
        for _, variant in ipairs(variants) do
            subtest("T12/form/" .. id .. "/" .. variant, function()
                local shiny = variant == "shiny"
                local pal = pet(p, id, shiny and 1 or 12, nil, not shiny and variant or nil, shiny)
                pal:StopBrain()
                checkTracks(pal,id,variant)
                for _, state in ipairs({ "idle", "walk", "run", "work", "attack", "hit", "pal_resting", "wake", "death" }) do
                    for facing = 0, 7 do
                        pal.Transform:SetRotation(facing * 45)
                        pal.sg:GoToState(state)
                        ok(pal.AnimState:GetCurrentAnimationLength() > 0, id .. " " .. variant .. " " .. state)
                    end
                end
                roundtrip(pal):Remove()
            end)
        end
    end
    for id in pairs(require("palcraft/tuning").SPHERES) do
        subtest("T12/ball/" .. id, function()
            local e = spawn(id)
            for _, anim in ipairs({ "idle", "filled" }) do
                e.AnimState:PlayAnimation(anim, true)
                ok(e.AnimState:GetCurrentAnimationLength() > 0, id .. " " .. anim)
            end
            roundtrip(e):Remove()
        end)
    end
    for _, id in ipairs(gear.Ordered) do
        subtest("T12/gear/" .. id, function()
            local e = spawn(id)
            ok(e.AnimState:GetCurrentAnimationLength() > 0, "gear idle " .. id)
            roundtrip(e):Remove()
        end)
    end
    for _, id in ipairs({ "pc_pal_ration", "pc_tribute_crate", "pc_ley_essence", "pc_skill_book", "pc_sphere_bag",
        "pc_season_core_spring", "pc_season_core_summer", "pc_season_core_autumn", "pc_season_core_winter" }) do
        subtest("T12/supply/" .. id, function()
            local e = spawn(id)
            local bank = ({ pc_tribute_crate = "pc_prop_pigking_crate", pc_skill_book = "pc_skillbook" })[id] or id
            eq(e.AnimState:GetBuild(), bank)
            eq(e.AnimState:GetBankHash(), hash(bank))
            ok(e.AnimState:GetCurrentAnimationLength() > 0, "supply pose " .. id)
            e = roundtrip(e)
            ok(e.AnimState:GetCurrentAnimationLength() > 0, "saved supply pose " .. id)
            e:Remove()
        end)
    end
    for _, def in ipairs(loop.BuildingRecipes) do
        subtest("T12/building/" .. def.prefab, function()
            local e = built(p, def.prefab, 3)
            if def.prefab == "pc_dark_terminal" then
                e.components.pal_base_terminal.level = 5
                e.components.pal_base_terminal:Sync()
                e:PushEvent("pal_station_dirty")
                eq(e.AnimState:GetBuild(), "pc_dark_terminal_lv5")
                eq(e.AnimState:GetBankHash(), hash("pc_dark_terminal_lv5"))
                e.AnimState:PlayAnimation("idle", true)
            end
            ok(e.AnimState:GetCurrentAnimationLength() > 0, "building idle " .. def.prefab)
            roundtrip(e):Remove()
        end)
    end
    subtest("T12/spa-three-residents", function()
        local spa = built(p, "pc_shadow_spa", 3)
        for _, id in ipairs({ "pigman", "beefalo", "bee" }) do
            local pal = pet(p, id)
            ok(spa.components.pal_workplace:Assign(pal, false))
        end
        spa = roundtrip(spa)
        eq(spa.components.pal_workplace.capacity, 3)
        eq(#spa.components.pal_workplace.residents, 3)
    end)
    do
        built(p, "ancient_altar", 6)
        local vein = built(p, "pc_pal_vein", 3)
        eq(vein.core_built, true) eq(vein.durability, 100)
        vein.components.workable:WorkedBy(p, 10)
        vein.components.timer:LongUpdate(3 * 480 + 1)
        wait(.1)
        eq(vein.durability, 90)
        for _ = 1, 2 do vein.components.workable:WorkedBy(p, 10) vein.components.timer:LongUpdate(3 * 480 + 1) wait(.1) end
        eq(vein.durability, 70)
        local essence = give(p, "pc_ley_essence")
        ok(vein:Maintain(essence, p)) eq(vein.durability, 100)
        vein = roundtrip(vein) eq(vein.core_built, true) eq(vein.durability, 100)
    end
    subtest("T12/shadow-monkey-native-void-capture", function()
        local wild = spawn("monkey", 3)
        wild:AddTag("nightmare")
        wild.components.health:SetPercent(.1)
        local sphere, c = ball(p, nil, "pc_void_sphere")
        ok(c:Throw(p, wild))
        sphere.Transform:SetPosition(wild.Transform:GetWorldPosition())
        roll(0, function() c:Land(false) end)
        eq(ok(c.record).species, "shadow_monkey")
        ok(not wild:IsValid())
    end)
    eq(failed, previous_failures, "all T12 subcases")
end)

test("T13 A-Life real cargo virtual travel and materialization", function()
    local host = require("palcraft/pal_alife")
    local p = player()
    local terminal, camp = base(p, 3)
    local output, bull = box(p, 0), pet(p, "beefalo", 5, camp)
    bull:StopBrain()
    local w, id = bull.components.pal_worker, bull.components.pal_genetics.id
    w.plan, w.route_open = { role = "haul", destination = logistics.ID(output) }, true
    for x = 90, 0, -9 do
        eq(TheWorld.Map:GetTileAtPoint(origin.x+x, 0, origin.z), WORLD_TILES.GRASS, "clean breadcrumb lane at x=" .. x)
        bull.Transform:SetPosition(origin.x+x, 0, origin.z)
        host.RecordOnlineStep(camp, bull, x == 0)
    end
    ok(#camp.alife_graph[id].path >= 10, "real ground breadcrumbs")
    local cargo = give(bull, "log", 3)
    cargo._alife_route = id
    bull.Transform:SetPosition(origin.x+90, 0, origin.z)
    p.Transform:SetPosition(origin.x+200, 0, origin.z)
    host.Tick(camp, 0)
    local a = ok(camp.alife_agents[id], "live scheduler creates agent")
    ok(w.virtual and a.lod ~= 0, "physical cargo virtualized")
    eq(a.escrow.count, 3)
    eq(items.Count(bull.components.inventory, "log"), 0, "cargo held once in escrow")
    host.Tick(camp, 2)
    ok(a.pos.x < origin.x+90, "agent travels towards warehouse")
    p.Transform:SetPosition(a.pos.x-10, 0, a.pos.z)
    host.Tick(camp, 0)
    eq(a.lod, 0, "near observer materializes agent")
    eq(w.virtual, nil)
    eq(items.Count(bull.components.inventory, "log"), 3, "same cargo restored once")
    eq(a.escrow, nil)
    ok(w.job and w.job.kind == "deliver", "resumes real delivery")
    eq(bull.sg.currentstate.name, "walk")
    bull:StopBrain()
    bull.components.locomotor:Stop()
    bull.Transform:SetPosition(output.Transform:GetWorldPosition())
    eq(w:Unload(camp, output), 3, "real warehouse receives cargo")
    eq(items.Count(output.components.container, "log"), 3)
    eq(items.Count(bull.components.inventory, "log"), 0)
    host.Tick(camp, 0)
    eq(items.Count(output.components.container, "log"), 3, "no duplicate commit")
end)

test("T14 native damage entry points, attack cadence and material ownership", function()
    local p = player()
    local bi, b = base(p, 3)
    local pal = pet(p, "pigman", 20, b)
    local c = pal.components
    local g, combat = c.pal_genetics, require("palcraft/pal_combat")
    pal:StopBrain()
    g:InstallCombat()
    local threat = spawn("spider", 2, 2)
    threat:StopBrain()
    local function loss(internal)
        local health = c.health.currenthealth
        if internal then c.combat:GetAttacked_Internal(threat, 12, nil, nil, nil, true)
        else c.combat:GetAttacked(threat, 12) end
        return health - c.health.currenthealth
    end
    local unbuffed = loss(false)
    near(loss(true),unbuffed)
    combat.Buff(pal, "test_shell", { reduction=.25 }, 10)
    local protected = loss(false)
    ok(protected>0 and protected<unbuffed,"buff reduces actual damage")
    near(loss(true),protected,"native attack and public skill must apply the same reduction")
    threat:Remove()
    c.combat:SetTarget(nil)
    local inventory = p.components.inventory
    local book = give(p,"pc_skill_book")
    ok(book:SetSkillBook("tidy_pickup",1,"tribute"))
    pal.Transform:SetPosition(origin.x + 11, 0, origin.z)
    local handle = require("palcraft/ui_actions").Handle
    local request={base_id=b.id, pal_id=g.id, args={slot=1,skill_id="tidy_pickup",book_guid=book.GUID,preset=skills.ActivePreset(pal)}}
    ok(handle(p,"skill_replace",request),"camp book at a distant job")
    eq(book:IsValid(),false)
    eq(g.skills[1],"tidy_pickup")
    local chest = box(p,4,2)
    local tool = give(chest,"pc_work_gear")
    local args={gear_id=tool.prefab,item_guid=tool.GUID,box_id=logistics.ID(chest)}
    request.args = args
    chest.components.pal_storage_owner.auto=false
    eq(handle(p,"gear_equip",request),nil,"revoked box rejects gear")
    eq(items.Count(chest.components.container,args.gear_id),1)
    chest.components.pal_storage_owner.auto=true
    ok(handle(p,"gear_equip",request),"stationed pet wears stored gear")
    eq(items.Count(chest.components.container,args.gear_id),0)
    eq(g.gear,args.gear_id)
    ok(handle(p,"gear_unequip",request),"return gear")
    eq(items.Count(inventory,args.gear_id),1)
    local dog=pet(p,"hound",20,nil,"flame_wolf")
    allprogress(p)
    ok(skills.SetMode(dog,"combat"))
    ok(skills.Learn(dog,"firestorm"))
    ok(skills.Learn(dog,"void_raid"))
    ok(skills.EquipSkill(dog,1,"firestorm"))
    ok(skills.EquipSkill(dog,2,"void_raid"))
    ok(skills.CommitCooldown(dog,"firestorm"))
    eq(skills.CanUseSkill(dog,"void_raid"),false,"a normal damage skill also occupies the attack window")
    local saved=ok(record.FromInst(dog))
    ok(dog.components.pal_companion:ApplyRecord(saved))
    eq(skills.CanUseSkill(dog,"void_raid"),false,"record round trip cannot refresh damage skills")
end)

test("T15 garden click and pollinator tags survive saving",function()
    local p, visitor = player(), player()
    local _, camp = base(p,3)
    local butterfly = pet(p,"butterfly",12,camp)
    local work = require("palcraft/work_plan")
    work.Apply(camp,p,butterfly,work.Encode("auto",{},nil,nil))
    local job=butterfly.components.pal_worker
    eq(job.plan.role,"auto")
    local saved=butterfly:GetSaveRecord()
    ok(saved.data.pal_career and saved.data.pal_career.id,"auto work preserves career history")
    eq(saved.data.pal_career.duty_role,nil,"automatic is a policy, not a duty")
    for _,prefab in ipairs({"planted_flower","pc_flower_daisy","pc_flower_moonflower"}) do
        local plant=spawn(prefab,4)
        plant:AddComponent("pal_garden_plant")
        plant.components.pal_garden_plant.owner=p.userid
        plant=roundtrip(plant)
        eq(plant:HasTag("pickable"),false,"held action does not harvest the garden")
        ok(plant:HasTag("noquickpick") and plant:HasTag("pc_garden_plant"),"explicit click")
        eq(plant:HasTag("flower"),prefab~="pc_flower_moonflower","native nectar eligibility")
        eq(plant.components.pickable:Pick(visitor),false,"not the owner")
        local before=items.Count(p.components.inventory,"petals")
        ok(plant.components.pickable:Pick(p),"owner can pick the saved flower")
        eq(items.Count(p.components.inventory,"petals"),before+1)
    end
end)

local index = 0
local function cleanup()
    for i = #entities, 1, -1 do
        local e = entities[i]
        if e:IsValid() then e:Remove() end
        -- In Winter's Feast, the vanilla leave callback removes the first
        -- match only. Retire the fixture from the other hunt list as well.
        local hunter = TheWorld.components.gingerbreadhunter
        if hunter and fixtures[e.userid] then hunter:OnPlayerLeft(e) end
    end
    entities = {}
    restoreTiles()
end
local function nextcase()
    cleanup()
    index = index + 1
    local case = cases[index]
    if not case then
        SendRPCToClient, SendModRPCToClient = toClient, toModClient
        print("E2E_DETAIL: offline fixture messages=" .. delivered)
        print("E2E_DETAIL: assertions=" .. assertions .. " scenarios=" .. #cases)
        print("E2E_SUMMARY: passed=" .. passed .. " failed=" .. failed)
        TheWorld:DoTaskInTime(.2, function() c_shutdown(false) end)
        return
    end
    local co = coroutine.create(case.fn)
    local function step()
        local success, delay = coroutine.resume(co)
        if not success then
            failed = failed + 1
            print("E2E_FAIL: " .. case.id .. " " .. tostring(delay))
        elseif coroutine.status(co) ~= "dead" then TheWorld:DoTaskInTime(delay, step) return
        else passed = passed + 1 print("E2E_PASS: " .. case.id) end
        TheWorld:DoTaskInTime(.1, nextcase)
    end
    print("E2E_DETAIL: START " .. case.id)
    step()
end
TheWorld:DoTaskInTime(1, nextcase)
