local H, S = require("harness"), require("support")
local items = require("palcraft/items")
local registry = require("palcraft/registry")
local world = require("palcraft/pal_world_loop")
local growth = require("palcraft/pal_growth")
local UIActions = require("palcraft/ui_actions")
local environment = require("t12").environment
local function active(player, item)
    player.components.inventory.activeitem = item
    item.components.inventoryitem.owner = player
end
local function overflow(player)
    local bag = S.item("backpack", false) bag:AddComponent("container")
    player.components.inventory:GiveItem(bag)
    player.components.inventory.overflow = bag.components.container
    return bag.components.container
end
local function find(list, id) for _, row in ipairs(list) do if row.id == id then return row end end end
H.test("Pack training: the owner's confirmed unlock is cosmetic, persistent and paid once", function()
    local training = require("palcraft/pack_training")
    local p = S.player()
    local pet = S.pet("hound",p,20)
    local g = pet.components.pal_genetics
    local inv = p.components.inventory
    pet.components.pal_bond:Set(90)
    g.career.hunts = training.HUNTS-1
    assert(inv:GiveItem(S.item("houndstooth",7)))
    H.equal(training.Apply(pet,p,pet.GUID),false)
    local victim = S.entity("spider")
    victim:AddComponent("health")
    victim:AddComponent("combat")
    victim:AddTag("monster")
    victim.components.health:DoDelta(-10000)
    training.OnKill(pet,{attacker=pet,victim=victim})
    H.equal(g.career.hunts,training.HUNTS)
    H.equal(training.Apply(pet,p,pet.GUID+1),false)
    local before = growth.GetStats(pet)
    H.near(before.scale,1.18)
    H.equal(items.Count(inv,"houndstooth"),7)
    assert(training.Apply(pet,p,pet.GUID))
    H.equal(training.Apply(pet,p,pet.GUID),false)
    H.equal(items.Count(inv,"houndstooth"),1)
    local after = growth.GetStats(pet)
    H.near(after.damage,before.damage)
    H.near(after.health,before.health)
    H.near(after.scale,1.35)
    local saved = assert(g:OnSave())
    H.equal(saved.career.tusk,true)
    H.equal(saved.form,"pack_leader")
    local appearance = require("palcraft/appearance")
    local function visible(key)
        local _,skin = appearance.HoundStyle("hound",saved)
        H.equal(skin,key)
    end
    visible("pc_hound_tusk_skin")
    saved.everstone = true
    visible("pc_hound_skin")
    saved.everstone = false
    saved.stage,saved.form,saved.rift_affinity,saved.career.ascended_from = "ascended","lunar_wolf","lunar","pack_leader"
    visible("pc_hound_tusk_skin")
    saved.career.ascended_from = "flame_wolf"
    H.equal(require("palcraft/record").Validate(saved),nil)
end)

local function button(widget, text)
    if widget.text == text and widget.onclick then return widget end
    for child in pairs(widget.children or {}) do local result = button(child, text) if result then return result end end
end
local function visitor(species)
    local p = S.player() local inst, base = S.base(p, 3)
    local fire = S.entity("firepit") fire:AddTag("campfire") fire.components.fueled = { IsEmpty = function() return false end }
    world.MarkSpeciesSeen(p.userid, species or "pigman")
    local stray S.roll(0, function() stray = world.TrySpawnStray(inst, 0) end)
    if type(stray) == "table" then p.Transform:SetPosition(stray.Transform:GetWorldPosition()) end
    return p, inst, base, stray
end

H.test("Audit01 P0: native inventory itemslots, cursor and overflow count once and pay upgrade alternatives", function()
    local p = S.player() local inst, base = S.base(p, 3)
    local inv, pack = p.components.inventory, overflow(p)
    H.equal(inv.slots, nil) H.equal(pack.itemslots, nil)
    inv:GiveItem(S.item("purplegem")) active(p, S.item("purplegem")) pack:GiveItem(S.item("dragon_scales"))
    world.RecordBossKill("dragonfly", p.userid, {})
    H.equal(items.Count(inv, "purplegem"), 2) H.equal(items.Count(inv, "dragon_scales"), 1)
    local snapshot = require("palcraft/management").BuildCampSnapshot(inst, p)
    H.equal(snapshot.upgrade.available, true) H.equal(base:Upgrade(p), true) H.equal(base.level, 4)
    H.equal(items.Count(inv, "purplegem"), 0) H.equal(items.Count(inv, "dragon_scales"), 0)
    H.equal(inv.activeitem, nil)
end)
H.test("Audit01 P0: overflow is not double-counted by upgrade quotes or payment", function()
    local p = S.player() local inst, base = S.base(p, 3) local pack = overflow(p)
    pack:GiveItem(S.item("purplegem")) pack:GiveItem(S.item("dragon_scales"))
    world.RecordBossKill("dragonfly", p.userid, {})
    H.equal(require("palcraft/management").BuildCampSnapshot(inst, p).upgrade.available, false)
    H.equal(base:Upgrade(p), false) H.equal(items.Count(pack, "purplegem"), 1)
end)
H.test("Audit02 P1: squad total limit rejects before allocating any new entity", function()
    local p = S.player() local inst, base = S.base(p, 4) local box = S.spawn("pc_pal_archive").components.pal_archive box.owner = p.userid
    S.pet("pigman", p).components.pal_worker:SetFollowOnly(false, inst)
    local data = S.data(p.userid, "beefalo") box.entries = { { id = "case-1", prefab = "pc_pal_sphere", record = data } }
    H.equal(box:Act(p, "squad_save", { slot = 1, members = { data.id } }), true)
    require("palcraft/tuning").COMPANION_LIMIT = 1
    local spawn, calls = SpawnPrefab, 0 SpawnPrefab = function(...) calls = calls + 1 return spawn(...) end
    local ok, why = box:Act(p, "squad_swap", { slot = 1 })
    H.equal(ok, false) H.equal(why, "COMPANION_LIMIT") H.equal(calls, 0)
    H.equal(#box.entries, 1) H.equal(base.squad_busy, nil) H.equal(registry.Count(p.userid), 1)
end)
H.test("Audit02 P1: retiring one pet permits one replacement at the exact total limit", function()
    local p, base, box, capture, previous, nextdata = require("t12").swap_scene()
    require("palcraft/tuning").COMPANION_LIMIT = 1
    H.equal(box:Act(p, "squad_swap", { slot = 1 }), true)
    H.equal(registry.Count(p.userid), 1) H.equal(registry.Pal(previous), nil) H.equal(registry.Pal(nextdata.id) ~= nil, true)
end)
H.test("Audit03 P1: player save carries finale progress across shards and merges both directions idempotently", function()
    local env = environment() local p = S.player() env.playerpost(p)
    world.RecordBossKill("alterguardian_phase3", p.userid, {})
    local saved = {} p:OnSave(saved) H.equal(saved.pc_boss_progress.version, 4)
    H.equal(saved.pc_boss_progress.bosses.alterguardian_phase3.count, 1)
    S.reset() TheWorld:AddTag("cave")
    local q = S.player() env.playerpost(q)
    world.RecordBossKill("dragonfly", q.userid, {}) q:OnLoad(saved)
    local progress = require("palcraft/pal_gear").ProgressFor(q)
    H.equal(progress.alterguardian_phase3.count, 1) H.equal(progress.dragonfly.count, 1)
    H.equal(TheWorld.components.pal_society.boss_personal[q.userid].alterguardian_phase3.count, 1)
    local _, capture = S.sphere(q, "pc_lunar_sphere")
    H.equal(capture:CanCaptureKind(require("palcraft/species").Get("moonmoth"), q), true)
    for i = 1, 3 do H.equal(world.GetBossProgress(q.userid).alterguardian_phase3.count, 1) end
    local again = {} q:OnSave(again) q:OnLoad(again)
    H.equal(q.pal_boss_progress.dragonfly.count, 1)
end)
H.test("Audit04 P1: Lv12 preserves multi-branch choice while single-branch species evolve naturally", function()
    local p = S.player()
    local hound = S.pet("hound", p, 11) local g = hound.components.pal_genetics
    g.growth.xp = growth.XpThresholds[12] - 1
    growth.AddXp(hound, 1, "contribution")
    H.equal(g.growth.level, 12) H.equal(g.growth.stage, "morphed") H.equal(g.growth.form, "base")
    p.components.inventory:GiveItem(S.item("redgem"))
    H.equal(growth.Evolve(hound, "flame_wolf", { inventory = p.components.inventory }), true)
    H.equal(g.growth.form, "flame_wolf") H.equal(items.Count(p.components.inventory, "redgem"), 0)
    local rabbit = S.pet("rabbit", p, 11) rabbit.components.pal_genetics.growth.xp = growth.XpThresholds[12] - 1
    growth.AddXp(rabbit, 1, "contribution") H.equal(rabbit.components.pal_genetics.growth.stage, "evolved")
end)
H.test("Audit05 P1: nightmare monkey is recognized and captured with a gated void sphere", function()
    local p = S.player() world.RecordBossKill("stalker_atrium", p.userid, {})
    local ball, capture = S.sphere(p, "pc_void_sphere")
    local monkey = S.entity("monkey", 4) monkey:AddComponent("health") monkey:AddTag("nightmare")
    H.equal(require("palcraft/rules").Target(p, monkey), true) H.equal(capture:Throw(p, monkey), true)
    ball.Transform:SetPosition(4, 0, 0) S.roll(0, function() capture:Land(false) end)
    H.equal(capture.record.species, "shadow_monkey") H.equal(monkey:IsValid(), false)
    local normal = S.entity("monkey") normal:AddComponent("health")
    H.equal(require("palcraft/rules").Target(p, normal), false)
end)
H.test("Audit06 P1: day-one pickup and harvested loot enter the accessible pack with no hidden cargo", function()
    local p = S.player() local pet = S.pet("pigman", p) local worker = pet.components.pal_worker
    H.equal(worker:StartScavenge(), true) local logs = S.item("log", 3)
    H.equal(worker:Pickup(logs), true) H.equal(items.Count(pet.components.container, "log"), 3)
    H.equal(items.InventoryCount(pet), 0)
    local plant = S.entity("berrybush") plant.components.pickable = { CanBePicked = function() return true end,
        Pick = function(_, collector) collector.components.inventory:GiveItem(S.item("berries", 2)) end }
    worker.job = { kind = "gather", target = plant, field = true }
    H.equal(worker:Complete(), true) H.equal(items.Count(pet.components.container, "berries"), 2)
    H.equal(items.InventoryCount(pet), 0)
    require("palcraft/quick").Handle(p, pet, "bag") H.equal(pet.components.container.opener, p)
    H.equal(items.Count(pet.components.container, "log"), 3)
    pet.components.container.full = true local more = S.item("rocks")
    H.equal(worker:Pickup(more), false) H.equal(more:IsValid(), true) H.equal(items.InventoryCount(pet), 0)
end)
H.test("Audit07 P1: downed snapshot and profile drive start, countdown and claim RPC into the original shell", function()
    local env = environment() require("ui_support")()
    local p = ThePlayer local inst, base = S.base(p, 3) local pet = S.pet("hound", p, 12)
    local g = pet.components.pal_genetics g.career.shell_id = "revival-shell"
    local ball, capture = S.sphere(p) capture:SetRecord(nil, { id = g.id, owner = p.userid, species = g.species, nickname = g.nickname, shell_id = "revival-shell" })
    p.components.inventory:GiveItem(S.item("nightmarefuel", 4)) pet.components.health:SetPercent(0) pet:PushEvent("death") pet:Remove()
    local function snapshot() return require("palcraft/management").BuildCampSnapshot(inst, p) end
    local row = assert(find(snapshot().pals, g.id))
    H.equal(row.downed, true) H.equal(row.revival.state, "lost") H.equal(type(row.revival.cost_text), "string")
    H.equal(snapshot().priority_notice.pal_id, g.id)
    local profile = require("widgets/pccompanionprofile")(row)
    assert(button(profile, "开始复活")).onclick()
    env.rpc[env.request.id](p, env.request.args[1])
    row = assert(find(snapshot().pals, g.id)) H.equal(row.revival.state, "healing") H.equal(row.revival.remaining > 0, true)
    S.advance(row.revival.remaining)
    row = assert(find(snapshot().pals, g.id)) H.equal(row.revival.state, "ready") H.equal(row.revival.can_claim, true)
    profile:SetPal(row) assert(button(profile, "领回原球")).onclick() env.rpc[env.request.id](p, env.request.args[1])
    H.equal(ball.GUID, capture.inst.GUID) H.equal(capture.record.id, g.id) H.equal(capture.record.level, 12)
    H.near(capture.record.health, .5) H.equal(find(snapshot().pals, g.id), nil)
end)
H.test("Audit08 P1: guard and life assignments switch mode and enforce exclusive executors", function()
    local p = S.player() local inst, base = S.base(p, 3) local pet = S.pet("beefalo", p)
    local plans = require("palcraft/work_plan") local worker = pet.components.pal_worker
    local skills, g = require("palcraft/pal_skills"), pet.components.pal_genetics
    H.equal(skills.Learn(pet, "instinct_strike"), true)
    local count = #g.learned_skills
    plans.Apply(base, p, pet, { role = "guard" }) H.equal(growth.GetStats(pet).mode, "combat")
    H.equal(g.skills[1], "instinct_strike") H.equal(#g.learned_skills, count)
    local target = S.item("log") H.equal(worker:Assign({ kind = "haul", target = target }), false)
    worker.job = { kind = "haul", target = target, field = true } H.equal(worker:Step(1), false)
    plans.Apply(base, p, pet, { role = "haul" }) H.equal(growth.GetStats(pet).mode, "work")
    H.equal(g.skills[1], "bulk_haul") H.equal(#g.learned_skills, count)
    H.equal(worker:Assign({ kind = "haul", target = target }), true)
end)
H.test("Audit09 P1: real gear modifiers grant dreadstone guards and lunar collar acid protection", function()
    local p = S.player() local inst, base = S.base(p, 4)
    for _, boss in ipairs({ "daywalker", "alterguardian_phase3", "lunarthrall_plant" }) do world.RecordBossKill(boss, p.userid, {}) end
    local shadow, lunar = S.pet("beefalo", p), S.pet("beefalo", p)
    shadow.components.pal_worker:SetFollowOnly(false, inst) lunar.components.pal_worker:SetFollowOnly(false, inst)
    H.equal(require("palcraft/pal_gear").Equip(shadow, "pc_dreadstone_collar"), true)
    H.equal(require("palcraft/pal_gear").Equip(lunar, "pc_lunar_collar"), true)
    local result = world.CheckRiftDefense(inst, { lunar_rift = true, shadow_rift = true })
    H.equal(result.guards[1], shadow.components.pal_genetics.id) H.equal(lunar._pal_acid_immune, true)
    H.equal(lunar:HasTag("acidrainimmune"), true) H.equal(#result.acid_protected, 1)
    require("palcraft/pal_gear").Equip(lunar, "pc_work_gear") world.CheckRiftDefense(inst, {})
    H.equal(lunar._pal_acid_immune, false) H.equal(lunar:HasTag("acidrainimmune"), false)
end)
H.test("Audit10 P1: real builder wrappers enforce camp levels and complete altar at the build position", function()
    local env = environment() local p = S.player() local inst, base = S.base(p, 1)
    local calls = 0 local builder = { inst = p, CanBuild = function() calls = calls + 1 return true end, DoBuild = function() calls = calls + 1 return true end }
    env.builderpost(builder)
    H.equal(builder:CanBuild("pc_flesh_nursery"), false) H.equal(builder:DoBuild("pc_pal_archive"), false) H.equal(calls, 0)
    base.level = 2 H.equal(builder:DoBuild("pc_flesh_nursery"), true)
    S.entity("ancient_altar_broken") H.equal(builder:CanBuild("pc_pal_vein"), false)
    S.entity("ancient_altar") H.equal(builder:CanBuild("pc_pal_vein"), true)
    H.equal(builder:DoBuild("pc_pal_vein", Vector3(100, 0, 0)), false)
    H.equal(builder:DoBuild("pc_pal_vein", Vector3(3, 0, 0)), true)
end)
H.test("Audit11 P2: borrowed mentor snapshot and permission branch teach only the requester's pupil", function()
    local env = environment() local p, q = S.player(), S.player("KU_pupil") local inst, base = S.base(p, 4) base:SetMember(q.userid, true)
    local teacher, pupil = S.pet("pigman", p, 20), S.pet("pigman", q)
    teacher.components.pal_worker:SetFollowOnly(false, inst) pupil.components.pal_worker:SetFollowOnly(false, inst)
    H.equal(world.RegisterMentor(p.userid, teacher, true), true)
    local tg, pg = teacher.components.pal_genetics, pupil.components.pal_genetics
    local snapshot = require("palcraft/management").BuildCampSnapshot(inst, q)
    local mentor = find(snapshot.pals, pg.id).mentor
    H.equal(mentor.available, true) H.equal(#mentor.borrowed > 0, true) H.equal(mentor.borrowed[1].teacher_id, tg.id)
    for serial = 1, 3 do
        teacher.components.pal_worker.last_activity = { kind = "chop", site = 7, time = GetTime(), serial = serial }
        pupil.components.pal_worker.last_activity = { kind = "chop", site = 7, time = GetTime(), serial = serial }
        H.equal(UIActions.Handle(q, "mentor_share", { base_id = base.id, pal_id = tg.id, args = { pupil_id = pg.id, skill_id = "replant", shared = true } }) ~= nil, true)
    end
    H.equal(TheWorld.components.pal_society.lessons[pg.id].replant.complete, true)
    H.equal(UIActions.Handle(q, "mentor_authorize", { base_id = base.id, pal_id = tg.id, args = { shared = false } }), nil)
    world.RegisterMentor(p.userid, teacher, false)
    H.equal(UIActions.Handle(q, "mentor_share", { base_id = base.id, pal_id = tg.id, args = { pupil_id = pg.id, skill_id = "timber_combo", shared = true } }), nil)
    H.equal(UIActions.Handle(p, "mentor_share", { base_id = base.id, pal_id = tg.id, args = { pupil_id = pg.id, skill_id = "replant", shared = true } }), nil)
end)
H.test("Audit12 P2: spa load preserves three residents and clamps forged capacity to facility limits", function()
    local spa = S.entity("pc_shadow_spa") spa:AddComponent("pal_workplace") local w = spa.components.pal_workplace
    w.role, w.capacity, w.residents = "home", 3, { "pal-a", "pal-b", "pal-c" }
    local saved = w:OnSave() saved.residents[4] = "pal-d" saved.capacity = 99
    local other = S.entity("pc_shadow_spa") other:AddComponent("pal_workplace") other.components.pal_workplace:OnLoad(saved)
    H.equal(other.components.pal_workplace.capacity, 3) H.equal(#other.components.pal_workplace.residents, 3)
    local bed = S.entity("pc_pal_bed") bed:AddComponent("pal_workplace") bed.components.pal_workplace:OnLoad(saved)
    H.equal(bed.components.pal_workplace.capacity, 1) H.equal(#bed.components.pal_workplace.residents, 1)
end)
H.test("Audit13 P2: archive profile dispatches by stored flag for inventory balls and collection entries", function()
    environment() require("ui_support")()
    local row = require("palcraft/snapshot").Pal(S.data()) row.stored = false
    local screen = require("screens/pcarchivescreen")({ id = "archive-test", entries = { row }, capacity = 48 })
    local action screen.Send = function(_, name) action = name end
    screen.selected = row screen:OpenProfile() assert(button(screen.profile_root, "存回收藏箱")).onclick()
    H.equal(action, "archive_store") row.stored = true screen:OpenProfile()
    assert(button(screen.profile_root, "单只取出")).onclick() H.equal(action, "archive_take")
end)
H.test("Audit14 P2: visitor preview supplies a meal GUID and omitted item GUID consumes one legitimate dish", function()
    local p, inst, base, stray = visitor("pigman") local pack = overflow(p)
    local meal = S.item("meatballs", 2) meal:AddComponent("edible") meal:AddTag("preparedfood") pack:GiveItem(meal)
    local _, capture = S.sphere(p)
    local snapshot = require("palcraft/management").BuildCampSnapshot(inst, p)
    H.equal(snapshot.wanderers[1].meal_guid, meal.GUID)
    local request = { base_id = base.id, args = { visitor_id = snapshot.wanderers[1].id, method = "meal" } }
    H.equal(UIActions.Handle(p, "wanderer_adopt", request) ~= nil, true)
    H.equal(items.Count(p.components.inventory, "meatballs"), 1) H.equal(capture.record.species, "pigman")
    H.equal(UIActions.Handle(p, "wanderer_adopt", request), nil) H.equal(items.Count(pack, "meatballs"), 1)
end)
H.test("Audit14 P2: missing sphere or failed adoption does not consume the visitor's meal", function()
    local p, inst, base, stray = visitor("pigman") local meal = S.item("meatballs") meal:AddComponent("edible") meal:AddTag("preparedfood")
    p.components.inventory:GiveItem(meal) local id = TheWorld.components.pal_society.strays[base.id].id
    local request = { base_id = base.id, args = { visitor_id = id, method = "meal" } }
    H.equal(UIActions.Handle(p, "wanderer_adopt", request), nil) H.equal(meal:IsValid(), true)
    local _, capture = S.sphere(p) capture.SetRecord = function() return false end
    H.equal(UIActions.Handle(p, "wanderer_adopt", request), nil)
    H.equal(items.Count(p.components.inventory, "meatballs"), 1) H.equal(TheWorld.components.pal_society.strays[base.id].wish_met, false)
end)
H.test("Audit14 P2: failure after writing a sphere rolls back the capture and meal together", function()
    local p, inst, base, stray = visitor("pigman")
    local meal = S.item("meatballs") meal:AddComponent("edible") meal:AddTag("preparedfood") p.components.inventory:GiveItem(meal)
    local _, capture = S.sphere(p) local set = capture.SetRecord
    capture.SetRecord = function(self, data) set(self, data) error("failed after write") end
    local request = { base_id = base.id, args = { visitor_id = TheWorld.components.pal_society.strays[base.id].id, method = "meal" } }
    H.equal(UIActions.Handle(p, "wanderer_adopt", request), nil)
    H.equal(capture.record, nil) H.equal(capture.inst._pal_filled:value(), false)
    H.equal(items.Count(p.components.inventory, "meatballs"), 1) H.equal(stray:IsValid(), true)
end)
H.test("Audit15 P2: native ingredient entity maps consume only empty unbound spheres among mixed balls", function()
    local env = environment() local p = S.player()
    local filled = S.sphere(p, nil, S.data()) local bound, bc = S.sphere(p)
    bc:SetRecord(nil, { id = "pal-bound", shell_id = "shell-bound", species = "pigman", nickname = "bound", owner = p.userid })
    local pack = overflow(p) local empty = S.sphere() pack:GiveItem(empty)
    local builder = { inst = p, GetIngredients = function() return { pc_pal_sphere = { [filled] = 1 } } end,
        CanBuild = function() return true end, DoBuild = function(self, id)
            for item in pairs(self:GetIngredients(id).pc_pal_sphere) do items.TakeOne(item):Remove() end return true
        end }
    env.builderpost(builder)
    H.equal(builder:CanBuild("pc_bait_sphere"), true) H.equal(builder:DoBuild("pc_bait_sphere"), true)
    H.equal(empty:IsValid(), false) H.equal(filled:IsValid(), true) H.equal(filled.components.pal_capture.record ~= nil, true)
    H.equal(bound:IsValid(), true) H.equal(bc.binding.id, "pal-bound")
    H.equal(builder:DoBuild("pc_night_sphere"), false)
end)
H.test("Audit15 P2: ConsumeByName crafting also protects filled shells and restores native methods on errors", function()
    local env = environment() local p = S.player() local filled = S.sphere(p, nil, S.data()) local empty = S.sphere(p)
    local consume = p.components.inventory.ConsumeByName
    local builder = { inst = p, DoBuild = function(self) self.inst.components.inventory:ConsumeByName("pc_pal_sphere", 1) return true end }
    env.builderpost(builder) H.equal(builder:DoBuild("pc_heavy_sphere"), true)
    H.equal(filled:IsValid(), true) H.equal(empty:IsValid(), false) H.equal(p.components.inventory.ConsumeByName, consume)
end)
H.test("Audit16 P2: Klaus and all three sea Bosses drop populated books with the catalog tier", function()
    local p = S.player()
    for _, id in ipairs({ "klaus", "malbatross", "crabking", "sharkboi" }) do
        local boss = S.entity(id) boss:AddComponent("health") boss.components.health:SetPercent(0)
        H.equal(world.ObserveBossDeath(boss, p), true)
        local book for _, entity in pairs(Ents) do if entity._pal_skill_book and entity._pal_skill_book.source == id then book = entity end end
        H.equal(book ~= nil, true) H.equal(book._pal_skill_book.skill_id, "agile_escape")
        H.equal(book._pal_skill_book.tier, require("palcraft/pal_skills").Books.pc_skillbook_agile_escape.tier)
    end
end)
H.test("Audit17 P2: saladmander visitors use native fruitdragon and breeding-only species cannot visit", function()
    local p, inst, base, stray = visitor("saladmander")
    H.equal(stray.prefab, "fruitdragon") H.equal(require("palcraft/species").FromWild(stray.prefab, stray).id, "saladmander")
    S.reset() p, inst, base, stray = visitor("frostfirehound")
    H.equal(stray, false) H.equal(TheWorld.components.pal_society.strays[base.id], nil)
end)
H.test("Audit18 P2: all six shipped sphere ANIM metadata tables contain idle and filled", function()
    local function u32(data, offset)
        local a, b, c, d = data:byte(offset, offset + 3) assert(d, "truncated ANIM") return a + b * 256 + c * 65536 + d * 16777216
    end
    for _, kind in ipairs({ "shadow", "bait", "dusk", "heavy", "void", "brilliant" }) do
        local process = assert(io.popen("unzip -p anim/pc_sphere_" .. kind .. ".zip anim.bin", "r"))
        local data = process:read("*a") process:close() H.equal(data:sub(1, 4), "ANIM")
        local count, offset, names = u32(data, 21), 25, {}
        for i = 1, count do
            local length = u32(data, offset) offset = offset + 4 names[data:sub(offset, offset + length - 1)] = true offset = offset + length
            local frames = u32(data, offset + 9) offset = offset + 13
            for j = 1, frames do
                H.equal(u32(data, offset + 16), 0) local elements = u32(data, offset + 20) offset = offset + 24 + elements * 40
            end
        end
        H.equal(names.idle, true) H.equal(names.filled, true)
    end
end)
H.test("Audit19 P2: native skins follow stage, shiny and everstone", function()
    local outfit = require("palcraft/companion_outfit")
    local appearance = require("palcraft/appearance") TheNet.IsDedicated = function() return false end
    local seen = {}
    for _, id in ipairs(require("palcraft/species").Ordered) do
        local def = require("palcraft/species").Get(id) local pet = S.entity(def.prefab) pet.pal_species = def
        local rig = require("palcraft/native_rig").Data[id]
        local base = rig and rig.skin or "pc_buddy_"..id
        local shiny = rig and rig.shiny or base.."_shiny"
        local branch = rig and rig.forms[def.forms[1].id] or base.."_"..def.forms[1].id
        local palette = appearance.Shiny[id] local signature = table.concat(palette, ",")
        H.equal(seen[signature], nil) seen[signature] = true H.equal(palette[4], 1)
        for stage, scale in pairs(appearance.Scales) do
            appearance.Apply(pet, { stage = stage, form = def.forms[1].id, shiny = true })
            local evolved = stage == "evolved" or stage == "ascended"
            H.equal(pet._pc_appearance.shiny, true)
            if id == "beefalo" then
                H.equal(pet.build, "beefalo_build") H.equal(pet.bank, "beefalo") H.equal(pet.facings, 6)
                H.equal(pet._pc_native_skin, evolved and "pc_gilt" or "pc_leaf")
                local layers = pet.override_builds or {}
                H.equal(next(layers), nil)
                H.equal(pet.overrides.beefalo_headbase.source, evolved and "pc_trail" or "pc_leaf")
                H.near(pet.symbol_tints.beefalo_body[1], .70)
            elseif appearance.IsHound(id) then
                H.equal(pet.build,appearance.Hound.builds[id]) H.equal(pet.bank,"hound") H.equal(pet.facings,4)
                local color,skin=appearance.HoundStyle(id,{stage=stage,form=def.forms[1].id,shiny=true})
                H.equal(pet._pc_native_skin,skin)
                H.equal(pet.overrides.hound_upperjaw.build,id=="hound" and evolved and "pc_hound_leaders" or "pc_canine_contract")
                if id == "hound" then
                    H.equal(pet.overrides.hound_upperjaw.source,evolved and "pc_pack_scar" or "pc_hound_braid")
                    H.equal(pet.overrides.hound_eye and pet.overrides.hound_eye.source,evolved and "pc_pack_scar_eye" or nil)
                    H.equal(pet.overrides.hound_ear and pet.overrides.hound_ear.source,evolved and "pc_pack_scar_ear" or nil)
                else
                    H.equal(pet.overrides.hound_ear.build,"pc_canine_contract")
                end
                for i=1,4 do H.near(pet.symbol_tints.hound_leg[i],color[i]) end
            elseif outfit.Base(id) then
                H.equal(pet.build,outfit.Base(id))
                H.equal(pet._pc_native_skin,evolved and rig.forms[def.forms[1].id] or rig.shiny)
                H.equal(pet.bank,rig.bank)
                H.near(pet.tint[1],1)
            else
                H.equal(pet.build,evolved and branch or shiny)
                H.equal(pet.bank,rig and rig.bank or pet.build)
                H.near(pet.symbol_tints.body[1],evolved and palette[1] or 1)
            end
            H.near(pet.scale, id=="hound" and stage=="evolved" and 1.18 or scale)
            appearance.Apply(pet, { stage = stage })
            H.equal(pet.build, id == "beefalo" and "beefalo_build" or appearance.Hound.builds[id] or outfit.Base(id) or evolved and branch or base)
        end
        appearance.Apply(pet, { stage = "ascended", form = "lunar_" .. id, rift_affinity = "lunar", shiny = true })
        H.equal(pet.glow[3] > pet.glow[1], true) H.equal(pet._pc_evolution_mark, nil)
        appearance.Apply(pet, { stage = "ascended", everstone = true, visual_stage = "cub", shiny = true })
        H.near(pet.scale, .72)
        H.equal(pet.build, id == "beefalo" and "beefalo_build" or appearance.Hound.builds[id] or outfit.Base(id) or shiny)
        if id == "beefalo" then
            H.equal(pet._pc_native_skin, "pc_leaf")
            H.equal(next(pet.override_builds or {}), nil)
        end
        H.equal(pet.bank, id == "beefalo" and "beefalo" or appearance.IsHound(id) and "hound" or rig and rig.bank or shiny)
        if id == "saladmander" then
            appearance.Apply(pet, { heated = true })
            H.equal(pet.glow[1] > pet.glow[3], true) H.equal(pet.build, base)
        end
    end
end)
H.test("Audit19 P2: form branches keep native banks and shadow glow", function()
    TheNet.IsDedicated = function() return false end
    local pet = S.entity("pc_pal_pigman") pet.pal_species = require("palcraft/species").Get("pigman")
    local rig = require("palcraft/native_rig").Data.pigman
    local appearance = require("palcraft/appearance")
    appearance.Apply(pet, { stage = "evolved", form = "forest_foreman" })
    H.equal(pet.build,"pig_build") H.equal(pet.overrides.pig_belt,nil)
    H.equal(pet.overrides.swap_hat.source,"pc_foreman_mane")
    H.equal(pet.overrides.swap_object,nil)
    appearance.Apply(pet, { stage = "evolved", form = "moon_pig", shiny = true, rift_affinity = "shadow" })
    H.equal(pet._pc_evolution_mark, nil) H.equal(pet.build, "werepig_build")
    H.equal(pet.overrides.pig_belt,nil) H.equal(pet.overrides.swap_hat.source,"pc_lunar_crest")
    H.equal(pet.glow[3] > pet.glow[2], true) H.equal(pet.bank, rig.bank)
    appearance.Apply(pet, { stage = "stage1", shiny = false }) H.equal(pet.light_override, 0) H.equal(pet._pc_evolution_mark, nil)
    local hound = S.entity("pc_pal_hound") hound.pal_species = require("palcraft/species").Get("hound")
    appearance.Apply(hound, { stage = "evolved", form = "pack_leader" }) H.equal(hound.build, "hound_ocean")
    H.equal(hound.overrides.hound_body,nil)
    H.equal(hound.overrides.hound_leg,nil)
    H.equal(hound.overrides.hound_tail.source,"pc_pack_scar_tail")
    H.near(hound.symbol_tints.hound_maw[1],.42)
    appearance.Apply(hound, { stage = "evolved", form = "flame_wolf" })
    H.equal(hound.build, "hound_ocean") H.equal(hound.overrides.hound_body.source,"flame_body")
    H.near(hound.symbol_tints.hound_maw[1],1)
    H.equal(hound.overrides.hound_tail,nil)
    appearance.Apply(hound, { stage = "stage1" })
    H.equal(hound.overrides.hound_body,nil)
    H.equal(table.concat(hound.tint, ","), "1,1,1,1")
end)
H.test("Audit19 P2: client spawn applies initial replicated form, scale and affinity without waiting for another dirty event", function()
    require("ui_support")() TheWorld.ismastersim = false TheNet.IsDedicated = function() return false end
    package.loaded["brains/pc_grassgekkobrain"] = {}
    local def = require("palcraft/species").Get("pigman") local prefab = require("palcraft/companion_factory").Make(def)
    local inst = prefab.fn()
    inst._pal_stage:set("ascended") inst._pal_form:set("moon_pig") inst._pal_rift_affinity:set("lunar")
    inst._pal_visual_scale:set(115) inst._pal_shiny:set(true)
    S.runTasks(inst)
    local rig = require("palcraft/native_rig").Data.pigman
    H.near(inst.scale, 1.15) H.equal(inst.bank, rig.bank)
    H.equal(inst._pc_appearance.build, rig.forms.moon_pig)
    H.equal(inst._pc_rig_build, rig.forms.moon_pig)
    H.equal(inst._pc_rig_physical, "werepig_build")
    H.equal(inst.overrides.swap_hat.source,"pc_lunar_crest")
    H.equal(inst.overrides.pig_belt,nil)
    H.equal(inst._pc_appearance.form, "moon_pig") H.equal(inst._pc_appearance.faction, "lunar")
end)
