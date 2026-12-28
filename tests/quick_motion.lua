local H, S = require("harness"), require("support")

local function field()
    local p = S.player()
    local pet = S.pet("pigman", p)
    local tree = S.entity("evergreen", 5, 0)
    tree:AddTag("tree")
    tree.components.workable = { GetWorkAction = function() return ACTIONS.CHOP end }
    tree.components.growable = { stage = 3 }
    local bush = S.entity("berrybush", 1, 0)
    bush:AddTag("pickable")
    bush.components.pickable = { CanBePicked = function() return true end }
    local log = S.item("log", 1)
    log.x = 2
    return p, pet, pet.components.pal_worker, tree, bush, log
end

H.test("Field motion: a fixed chop order switches modes and ignores closer pickups and bushes", function()
    local quick, skills = require("palcraft/quick"), require("palcraft/pal_skills")
    local p, pet, w, tree, _, log = field()
    local sapling = S.entity("evergreen", 3, 0)
    sapling:AddTag("tree")
    sapling.components.workable, sapling.components.growable = tree.components.workable, { stage = 1 }
    assert(skills.SetMode(pet, "combat"))
    local rpc = {}
    require("palcraft/field_order").Install({ modname = "field-motion",
        AddModRPCHandler = function(_, key, fn) rpc[key] = fn end })
    rpc.PC_FIELD_ORDER(p, pet.components.pal_genetics.id, "chop", 0, 0, 2)
    H.equal(require("palcraft/pal_growth").GetStats(pet).mode, "work")
    H.equal(skills.ActivePreset(pet), "camp")
    H.equal(quick.Step(pet, .5), true)
    H.equal(w.job.kind, "chop")
    H.equal(w.job.target, tree)
    H.equal(w.job.field, true)
    quick.StartAt(p, pet, "haul", 0, 0, 2)
    H.equal(quick.Step(pet, .5), true)
    H.equal(w.job.kind, "haul")
    H.equal(w.job.target, log)
end)

H.test("Field motion: an occupied over-limit slot blocks field orders before leaving the camp", function()
    local quick, skills = require("palcraft/quick"), require("palcraft/pal_skills")
    local p, pet, w = field()
    assert(skills.SetMode(pet, "combat"))
    local baseinst, base = S.base(p)
    base.workers[pet] = true
    w.base, w.followonly = baseinst, false
    if not pet.components.container then pet:AddComponent("container") end
    local bag, cargo = pet.components.container, S.item("log")
    bag.maxslots = 4
    assert(bag:GiveItem(cargo, 4))
    H.equal(quick.StartAt(p, pet, "chop", 0, 0, 2), "PACK_FULL")
    local ok, reason = w:StartScavenge()
    H.equal(ok, false)
    H.equal(reason, "PACK_FULL")
    H.equal(w.base, baseinst)
    H.equal(base.workers[pet], true)
    H.equal(w.followonly, false)
    H.equal(w.quick, nil)
    H.equal(bag:GetItemInSlot(4), cargo)
    H.equal(skills.ActivePreset(pet), "adventure")
end)

H.test("Field motion: scavenge keeps its mixed nearest-target policy", function()
    local quick = require("palcraft/quick")
    local _, pet, w, tree, bush, log = field()
    assert(w:StartScavenge())
    for _, pair in ipairs({ { bush, "gather" }, { log, "haul" }, { tree, "chop" } }) do
        H.equal(quick.Step(pet, .5), true)
        H.equal(w.job.kind, pair[2])
        H.equal(w.job.target, pair[1])
        w:CancelJob()
        pair[1]:Remove()
    end
end)

H.test("Field motion: rejected mode changes leave the previous duty intact", function()
    local quick, skills = require("palcraft/quick"), require("palcraft/pal_skills")
    local p, pet, w = field()
    assert(skills.SetMode(pet, "combat"))
    local previous = { kind = "guard" }
    w.followonly, w.job = false, previous
    pet.components.pal_genetics._studying = true
    H.equal(quick.StartAt(p, pet, "chop", 0, 0, 2), "BUSY")
    local ok, reason = w:StartScavenge()
    H.equal(ok, false)
    H.equal(reason, "BUSY")
    pet.components.pal_genetics._studying = nil
    pet.components.combat.target = S.entity("hound")
    H.equal(quick.StartAt(p, pet, "haul", 0, 0, 2), "先撤离战斗再安排工作")
    H.equal(w.job, previous)
    H.equal(w.followonly, false)
    H.equal(w.quick, nil)
    H.equal(require("palcraft/pal_growth").GetStats(pet).mode, "combat")
    H.equal(skills.ActivePreset(pet), "adventure")
end)

H.test("Field motion: blocked work cannot detach a stationed worker or cancel a mixed trip", function()
    local quick = require("palcraft/quick")
    local p, pet, w, tree, bush, log = field()
    local baseinst, base = S.base(p)
    base.workers[pet] = true
    w.base, w.followonly = baseinst, false
    pet.components.pal_genetics.career.work_preferences = {haul="blocked"}
    H.equal(quick.StartAt(p,pet,"haul",0,0,2),"请先解除工种禁止")
    H.equal(w.base,baseinst)
    H.equal(w.quick,nil)
    bush:Remove()
    assert(w:StartScavenge())
    assert(quick.Step(pet,.5))
    H.equal(w.job.target,tree)
    H.equal(w.job.kind,"chop")
    H.equal(log:IsValid(),true)
end)

H.test("Field motion: assignment failure ends the order instead of retrying the same target", function()
    local quick = require("palcraft/quick")
    local p, pet, w = field()
    local attempts = 0
    function w:Assign()
        attempts = attempts + 1
        return false, "NO_JOB"
    end
    quick.StartAt(p, pet, "chop", 0, 0, 2)
    H.equal(quick.Step(pet, .5), false)
    H.equal(quick.Step(pet, .5), false)
    H.equal(attempts, 1)
    H.equal(w.quick, nil)
    H.equal(w.followonly, true)
    H.equal(w.status, "blocked")
    H.equal(w.status_text, "NO_JOB")
    assert(w:StartScavenge())
    H.equal(quick.Step(pet, .5), false)
    H.equal(w.scavenge, nil)
    H.equal(w.quick, nil)
end)
