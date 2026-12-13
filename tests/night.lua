local H, S = require("harness"), require("support")

local function scene()
    S.reset()
    for _, name in ipairs({"pal_base_terminal", "pal_worker", "pal_career", "pal_workplace"}) do
        package.loaded["components/" .. name] = nil
    end
    local camp = S.entity("pc_dark_terminal")
    camp._pal_mode = {set = function() end}
    local base = require("components/pal_base_terminal")(camp)
    camp.components.pal_base_terminal, base.owner = base, "KU_test"
    local function pet(id)
        local inst = S.pet()
        inst.pal_species = require("palcraft/species").Get(id or "pigman")
        local c = inst.components
        c.pal_companion.owner = base.owner
        c.pal_genetics = require("components/pal_genetics")(inst)
        c.pal_sanity = require("components/pal_sanity")(inst)
        c.pal_worker = require("components/pal_worker")(inst)
        c.pal_career = require("components/pal_career")(inst)
        c.locomotor = { Stop = function() inst.goal = nil end, GoToPoint = function(_, point) inst.goal = point.x end }
        base.workers[inst], c.pal_worker.base = true, camp
        return inst, c.pal_worker
    end
    local function bed(x)
        local inst = S.entity("pc_pal_bed", x)
        local w = require("components/pal_workplace")(inst)
        inst.components.pal_workplace = w
        w.base, w.role = base.id, "home"
        inst.components.pal_rest = { owner = base.owner, spa = false }
        table.insert(base.candidates, inst)
        return inst
    end
    TheWorld.state.isnight = true
    return base, pet, bed
end

H.test("field workers return to their assigned bed even with no food and retain cargo", function()
    local base, pet, bed = scene()
    local pig, w = pet()
    local home = bed(5)
    home.components.pal_workplace:Assign(pig)
    bed(20)
    pig.x, pig.components.pal_sanity.hunger = 200, 60
    local log = S.entity("log")
    pig.components.inventory = {itemslots = {log}}
    local feeder = S.entity("pc_pal_feeder", 25)
    feeder.components.pal_feeder, feeder.components.pal_supply = {}, {owner = base.owner}
    feeder.components.container = {slots = {}}
    table.insert(base.candidates, feeder)
    H.equal(w:RecoveryStep(), true)
    H.equal(pig.goal, home.x)
    H.equal(w.meal_missing, true)
    pig.x = home.x
    w:RecoveryStep()
    H.equal(w.rest_target, home)
    H.equal(w:Cargo(), log)
    TheWorld.state.isnight = false
    H.equal(w:RecoveryStep(), false)
    H.equal(w:CanWork(), true)
    H.equal(w.base, base.inst)
end)

H.test("unassigned sleepers use only free beds and otherwise return to the terminal", function()
    local base, pet, bed = scene()
    local home = bed(7)
    local a, first = pet()
    local b, second = pet()
    a.x, b.x = 50, 55
    first:RecoveryStep()
    second:RecoveryStep()
    H.equal(a.goal, home.x)
    H.equal(b.goal, base.inst.x)
    first:SetStandby(true)
    second:RecoveryStep()
    H.equal(b.goal, home.x)
    H.equal(first:NightRestDue(), false)
end)

H.test("followers remember a camp, respect overnight follow orders and refuse revoked homes", function()
    local base, pet, bed = scene()
    local pig, w = pet()
    bed(8)
    H.equal(w:SetFollowOnly(true), true)
    pig.x = 250
    H.equal(w:NightRestDue(), true)
    H.equal(w:OnSave().sleep_base_id, base.id)
    w:RecoveryStep()
    H.equal(pig.goal, 8)
    H.equal(w.base, nil)
    H.equal(w.followonly, true)
    w:InterruptRest(true)
    H.equal(w:NightRestDue(), false)
    TheWorld.state.cycles = TheWorld.state.cycles + 1
    H.equal(w:NightRestDue(), true)
    base.owner = "KU_someone_else"
    H.equal(w:NightRestDue(), false)
end)

H.test("night shifts are exempt and a voluntary break is interruptible at full needs", function()
    local _, pet = scene()
    local _, mole = pet("mole")
    H.equal(mole:NightRestDue(), false)
    H.equal(mole:NeedsRecovery(), false)
    local pig, w = pet()
    pig.components.pal_genetics.traits = {"perpetual"}
    pig.components.pal_career.profile.shift = "night"
    H.equal(w:NeedsRecovery(), false)
    H.equal(w:RequestRest(), true)
    H.equal(w:NeedsRecovery(), true)
    w:InterruptRest()
    H.equal(w:NeedsRecovery(), false)
end)

local function sleeper()
    local _, pet, bed = scene()
    local pig, worker = pet()
    local needs, health = pig.components.pal_sanity, pig.components.health
    for _, key in ipairs({"_pal_hunger", "_pal_sanity", "_pal_state"}) do pig[key] = {set = function() end} end
    function pig:WatchWorldState(key, fn)
        H.equal(key, "isnight")
        self.nightChanged = fn
    end
    function pig:StopWatchingWorldState(key, fn)
        H.equal(self.nightChanged, fn)
        self.nightChanged = nil
    end
    TheWorld.state.timeinphase = 0
    needs.sanity, health.currenthealth, health.maxhealth = 20, 40, 200
    return pig, needs, health, worker, bed
end

H.test("sleeping through a short night restores at least half even without a bed", function()
    for _, expected in ipairs({50, 55, 65, 75}) do
        local pig, needs, health, worker, bed = sleeper()
        if expected > 50 then
            local home = bed(0)
            home.components.pal_workplace.quality = expected == 65 and 2 or 1
            home.components.pal_rest.spa = expected == 75
            worker.rest_target = home
        end
        TheWorld.state.isnight = false
        needs:BeginSleep()
        TheWorld.state.isnight = true
        pig:nightChanged(true)
        TheWorld.state.timeinphase = 28 / 30
        needs:UpdateSleep(TheWorld.state.timeinphase)
        TheWorld.state.isnight = false
        pig:nightChanged(false)
        needs:EndSleep()
        H.near(needs.sanity, 20 + expected)
        H.near(health.currenthealth, 40 + 2 * expected)
    end
end)

H.test("late sleep, waking and restarting only count time actually asleep", function()
    local _, needs, health = sleeper()
    TheWorld.state.timeinphase = .25
    needs:BeginSleep()
    TheWorld.state.timeinphase = .5
    needs:EndSleep()
    needs:BeginSleep()
    needs:EndSleep()
    TheWorld.state.timeinphase = .75
    needs:BeginSleep()
    TheWorld.state.timeinphase = 1
    needs:EndSleep()
    H.near(needs.sanity, 45)
    H.near(health.currenthealth, 90)
end)

H.test("sleep cannot bank recovery during combat or revive a dead companion", function()
    local pig, needs, health = sleeper()
    needs:BeginSleep()
    pig.components.combat.target = S.entity("hound")
    needs:UpdateSleep(.5)
    pig.components.combat.target = nil
    TheWorld.state.timeinphase = .5
    needs:EndSleep()
    H.near(health.currenthealth, 40)
    needs:BeginSleep()
    health.currenthealth = 0
    TheWorld.state.timeinphase = 1
    needs:EndSleep()
    H.near(health.currenthealth, 0)
    H.near(needs.sanity, 20)
end)
