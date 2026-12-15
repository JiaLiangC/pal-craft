local H, S = require("harness"), require("support")
H.test("T07: day-one scavenging uses the owner's ten-tile moving circle", function()
    local p = S.player() local pet = S.pet("pigman", p)
    H.equal(pet.components.pal_worker:StartScavenge(), true)
    H.equal(pet.components.pal_worker.scavenge, true)
    local near = S.item("log") near.x = 39
    local far = S.item("log") far.x = 41
    require("palcraft/quick").Step(pet, .5)
    H.equal(pet.components.pal_worker.job.target, near)
    H.equal(far.components.inventoryitem.owner, nil)
    H.equal(S.pet("hound", p).components.pal_worker:StartScavenge(), false)
end)
H.test("T07: six districts require real activity in addition to spatial layout", function()
    local p = S.player() local baseinst, base = S.base(p)
    local district = require("palcraft/pal_district") H.equal(#district.Districts, 6)
    local sign, zone = S.station(base, "area") zone.configurable = true
    local field = S.box(p, base, nil, 8, 0) zone.source = field.components.pal_storage_owner.id
    H.equal(district.EvaluateBase(baseinst).districts[1].active, false)
    base.activities.handoff = { anchor = sign.GUID }
    local result = district.EvaluateBase(baseinst)
    H.equal(result.districts[1].active, true) H.near(result.bonuses.loading_speed, .25)
    H.equal(base.district_seen.golden_forestry, true)
    field.x = 17 H.equal(district.EvaluateBase(baseinst).districts[1].active, false)
end)
H.test("T07: aroma kitchen, garden, recovery, logistics and forge layouts activate", function()
    local p = S.player() local baseinst, base = S.base(p)
    local cook = S.entity("cookpot") cook.components.stewer = {}
    local fridge = S.entity("icebox", 2) fridge:AddTag("fridge")
    local food = S.box(p, base, nil, 3) food.components.pal_storage_owner.filter = "food"
    local hive = S.entity("beebox", 30) hive:AddTag("beebox")
    for i = 1, 4 do S.entity("flower", 30 + i):AddTag("flower") end
    S.entity("farm_soil", 30):AddTag("soil") S.entity("farm_soil", 34):AddTag("soil")
    local spa = S.entity("pc_shadow_spa", 60) spa:AddComponent("pal_rest") spa.components.pal_rest.spa = true
    local bed = S.entity("pc_pal_bed_improved", 62) bed:AddComponent("pal_rest") bed.components.pal_rest.improved = true
    local fuel = S.box(p, base, nil, 5) fuel.components.pal_storage_owner.filter = "fuel"
    local ore = S.box(p, base, nil, 6) ore.components.pal_storage_owner.filter = "ore"
    local forge = S.entity("pc_pal_furnace", 4) forge.components.pal_furnace = {}
    base.activities = { cooked = { anchor = cook.GUID }, apiary = { anchor = hive.GUID }, healed = { anchor = spa.GUID },
        delivered = { anchor = baseinst.GUID }, smelted = { anchor = forge.GUID } }
    local rows = require("palcraft/pal_district").EvaluateBase(baseinst).districts
    for i = 2, 6 do H.equal(rows[i].active, true) end
end)
H.test("T07: classic logger duo requires a real shared handoff and catalog has twelve duos", function()
    local p = S.player() local a, b = S.pet("pigman", p), S.pet("beefalo", p)
    local loop = require("palcraft/pal_world_loop") H.equal(#loop.Duos, 12)
    H.equal(loop.TriggerDuoHandshake(a, b), false)
    a.components.pal_worker.last_activity = { kind = "handoff", site = "same", time = 0 }
    b.components.pal_worker.last_activity = { kind = "handoff", site = "same", time = 0 }
    H.equal(loop.TriggerDuoHandshake(a, b), true)
    H.equal(TheWorld.components.pal_society.duos[p.userid].golden_loggers, true)
    b.x = 90 H.equal(loop.TriggerDuoHandshake(a, b), false)
end)
H.test("T07: stray spawning requires a seen species and adoption creates a valid v4 record", function()
    local p = S.player() local inst, base = S.base(p)
    local fire = S.entity("firepit") fire:AddTag("campfire") fire.components.fueled = { IsEmpty = function() return false end }
    local loop = require("palcraft/pal_world_loop")
    S.roll(0, function() H.equal(loop.TrySpawnStray(inst, 0), false) end)
    loop.MarkSpeciesSeen(p.userid, "pigman") TheWorld.state.cycles = 1
    local stray
    S.roll(0, function() stray = loop.TrySpawnStray(inst, 1) end)
    H.equal(type(stray), "table")
    p.Transform:SetPosition(stray.Transform:GetWorldPosition())
    local food = S.item("meatballs") food:AddComponent("edible") food:AddTag("preparedfood") p.components.inventory:GiveItem(food)
    H.equal(loop.MeetStrayWish(stray, p, food), true)
    p.components.sanity.current = 0 local _, capture = S.sphere(p)
    H.equal(loop.AdoptStray(stray, p, capture.inst), true)
    H.equal(capture.record.version, 4) H.equal(capture.record.stage, "stage1") H.equal(capture.record.bond, 25)
    H.equal(p.components.sanity.current, 0) H.equal(TheWorld.components.pal_society.strays[base.id], nil)
end)
