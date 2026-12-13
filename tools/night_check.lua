-- Disposable dedicated QA world only, after dispatch_check.lua.
local q = assert(rawget(_G, "PalCraftDispatchQA"))
local p = assert(AllPlayers[1])
local pig, base = q.pig, q.base
local w, career = pig.components.pal_worker, pig.components.pal_career
local x, _, z = base.inst.Transform:GetWorldPosition()
local bed = SpawnPrefab("pc_pal_bed")
bed.Transform:SetPosition(x - 4, 0, z - 3)
bed:PushEvent("onbuilt", {builder = p})
q.bed = bed
base:Scan()
assert(bed.components.pal_workplace:Assign(pig, false))
local station = career:GetStation()
assert(station)
local here = require("palcraft/rules").SafeGround
local function place()
    for i = 0, 31 do
        local a = i * math.pi / 16
        local function pt(d) return x+math.cos(a)*d, 0, z+math.sin(a)*d end
        local valid = true
        for d = 2, 40, 2 do if not here(pt(d)) then valid = false break end end
        if valid then
            station.Transform:SetPosition(pt(40))
            pig.Transform:SetPosition(pt(38))
            return true
        end
    end
end
assert(place(), "no reachable field around this test camp")
local log = SpawnPrefab("log")
log.Transform:SetPosition(pig.Transform:GetWorldPosition())
assert(w:Pickup(log))
pig.components.pal_sanity.hunger = 100
career.profile.shift = "day"
local function phase(name)
    TheWorld:PushEvent("ms_setclocksegs", {day = 8, dusk = 4, night = 4})
    TheWorld:PushEvent("ms_setphase", name)
end
local function report(label)
    print("[Pal-Craft Sleep]", label, TheWorld.state.phase, career:StatusText(), pig.sg.currentstate.name,
        w.rest_target == bed, w:LoadCount(), career:GetStation() == station, math.sqrt(pig:GetDistanceSqToInst(bed)))
end
phase("dusk")
w:SetStandby(false)
TheWorld:DoTaskInTime(2, function() report("depart") phase("night") end)
TheWorld:DoTaskInTime(23, function()
    report("bedtime")
    if w.rest_target == bed and w:LoadCount() > 0 and pig.sg.currentstate.name == "pal_resting" then
        print("[Pal-Craft Sleep] PASS came home with cargo")
    end
    phase("day")
end)
TheWorld:DoTaskInTime(27, function()
    TheSim:SetTimeScale(1)
    report("dawn")
    if not w.in_routine and career:GetStation() == station and pig.sg.currentstate.name ~= "pal_resting" then
        print("[Pal-Craft Sleep] PASS resumed original assignment")
    end
end)
TheSim:SetTimeScale(4)
