local H, S = require("harness"), require("support")
local function nursery(advanced, rainbow, secondowner)
    local p = S.player() local _, base = S.base(p, 3)
    if secondowner then base:SetMember(secondowner, true) end
    local inst = S.entity("pc_flesh_nursery") inst:AddComponent("container") inst.components.container:WidgetSetup(inst.prefab)
    inst:AddComponent("pal_nursery") local n = inst.components.pal_nursery n.owner = p.userid
    local a, b = S.data(p.userid, "firehound"), S.data(secondowner or p.userid, "icehound")
    a.abilities, b.abilities = { "swift_foot", "glutton" }, { "sturdy", "healer" }
    inst.components.container:GiveItem(S.sphere(nil, nil, a), 1)
    inst.components.container:GiveItem(S.sphere(nil, nil, b), 2)
    inst.components.container:GiveItem(S.item(advanced and "royal_jelly" or "honey", advanced and 1 or 3), 3)
    if rainbow then inst.components.container:GiveItem(S.item("opalpreciousgem"), 4) end
    return p, inst, n, a, b, base
end
H.test("T09: advanced breeding inherits selected abilities and rainbow guarantees cub mutation", function()
    local p, inst, n, a, b = nursery(true, true)
    n.selection = { { id = a.id, ability = "glutton" }, { id = b.id, ability = "healer" } }
    H.equal(n:Begin(p), true) local d = assert(n.offspring)
    H.equal(d.species, "frostfirehound") H.equal(d.stage, "cub") H.equal(d.form, "base") H.equal(d.level, 1)
    H.equal(d.bond, 25) H.equal(d.gear, nil) H.equal(d.abilities[1], "glutton") H.equal(d.abilities[2], "healer")
    H.equal(inst.components.container:GetItemInSlot(3), nil) H.equal(inst.components.container.canbeopened, false)
    H.equal(n:Begin(p), false)
end)
H.test("T09: basic breeding selects one parent trait and tenth advanced attempt is guaranteed", function()
    local p, inst, n = nursery(false, false)
    H.equal(n:Begin(p), true) H.equal(#n.offspring.abilities, 1)
    H.equal(n.duration, require("palcraft/tuning").INCUBATION_BASIC_TIME)
    S.reset() p, inst, n = nursery(true, false)
    TheWorld.components.pal_society.mutation_pity[p.userid] = 9
    S.roll(.99, function() H.equal(n:Begin(p), true) end)
    H.equal(n.offspring.species, "frostfirehound") H.equal(n:Misses(p.userid), 0)
end)
H.test("T09: mutation chance is ten percent, misses persist and child is locked before save", function()
    local p, inst, n = nursery(true, false)
    S.roll(.11, function() H.equal(n:Begin(p), true) end) H.equal(n.offspring.species ~= "frostfirehound", true)
    H.equal(n:Misses(p.userid), 1)
    local d, saved = S.copy(n.offspring), n:OnSave()
    local replacement = require("components/pal_nursery")(inst) replacement:OnLoad(saved) S.runTasks(inst)
    H.equal(replacement.offspring.id, d.id) H.equal(replacement.offspring.species, d.species)
    H.equal(TheWorld.components.pal_society.breeding_locks[n.id].offspring.id, d.id)
end)
H.test("T09: shared breeding requires both owners to approve the same recipient", function()
    local p, inst, n, a, b = nursery(true, false, "KU_other") local q = S.player("KU_other")
    H.equal(n:Begin(p), false) H.equal(n:AuthorizeParent(p, 1, p.userid), true)
    H.equal(n:Begin(p), false) H.equal(n:AuthorizeParent(q, 2, p.userid), true)
    H.equal(n:Begin(p), true) H.equal(n.offspring.owner, p.userid)
end)
H.test("T09: death and revival retain growth, abilities, skills and medals but drop gear", function()
    local p = S.player() local inst, base = S.base(p, 3) local pet = S.pet("hound", p, 20)
    pet.components.pal_genetics.medals = { "dragonfly", "deerclops" }
    require("palcraft/pal_gear").Equip(pet, "pc_fang_badge")
    local _, ball = S.sphere(p) local g = pet.components.pal_genetics g.career.shell_id = "old-shell"
    ball:SetRecord(nil, { id = g.id, species = g.species, owner = p.userid, nickname = g.nickname, shell_id = "old-shell" })
    p.components.inventory:GiveItem(S.item("nightmarefuel", 4))
    pet.components.health:SetPercent(0) pet:PushEvent("death")
    local entry = assert(TheWorld.components.pal_society.revivals[g.id])
    H.equal(entry.record.level, 20) H.equal(entry.record.gear, nil) H.equal(#entry.record.medals, 2)
    local dropped = false for _, e in pairs(Ents) do if e.prefab == "pc_fang_badge" and not e.components.inventoryitem.owner then dropped = true end end H.equal(dropped, true)
    pet:Remove()
    require("palcraft/revival").Handle(base, p, "revive_start", g.id) S.advance(1000)
    require("palcraft/revival").Handle(base, p, "revive_claim", g.id)
    H.equal(ball.record.level, 20) H.equal(#ball.record.medals, 2) H.near(ball.record.health, .5)
    H.equal(TheWorld.components.pal_society.revivals[g.id], nil)
end)
H.test("T09: Lv20 shared mentor needs three new safe demonstrations and teaches only compatible skills", function()
    local p, q = S.player(), S.player("KU_other") local inst, base = S.base(p, 4) base:SetMember(q.userid, true)
    local teacher, pupil = S.pet("pigman", p, 20), S.pet("pigman", q)
    teacher.components.pal_worker:SetFollowOnly(false, inst) pupil.components.pal_worker:SetFollowOnly(false, inst)
    local world = require("palcraft/pal_world_loop") H.equal(world.RegisterMentor(p.userid, teacher, true), true)
    for serial = 1, 3 do
        teacher.components.pal_worker.last_activity = { kind = "chop", site = 7, time = GetTime(), serial = serial }
        pupil.components.pal_worker.last_activity = { kind = "chop", site = 7, time = GetTime(), serial = serial }
        H.equal(world.MentorTeach(teacher, pupil, "replant"), true)
        H.equal(world.MentorTeach(teacher, pupil, "replant"), false)
    end
    local known = false for _, id in ipairs(pupil.components.pal_genetics.learned_skills) do if id == "replant" then known = true end end
    H.equal(known, true) H.equal(pupil.components.pal_genetics.growth.xp, 20)
end)
return { nursery = nursery }
