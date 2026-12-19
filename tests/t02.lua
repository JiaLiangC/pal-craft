local H, S = require("harness"), require("support")
local record, tuning = require("palcraft/record"), require("palcraft/tuning")
H.test("T02: visitors roll a single one-in-fifty shiny trial, wild captures one-in-two-hundred", function()
    for _,denominator in ipairs({50,200}) do
        local rolls=0
        local function draw(n)
            if n==50 or n==200 then rolls=rolls+1 H.equal(n,denominator) end
            return 1
        end
        local data=require("palcraft/pal_traits").RollWild("bee",{stray=denominator==50,random=draw})
        H.equal(data.shiny,true)
        H.equal(rolls,1)
    end
end)
H.test("T02: six balls use the correct contextual multipliers and finale gates", function()
    local p = S.player()
    local cases = { { "pc_pal_sphere", "pigman", {}, 1 }, { "pc_bait_sphere", "pigman", {}, 1.6 },
        { "pc_night_sphere", "pigman", { night = true }, 1.6 }, { "pc_heavy_sphere", "beefalo", {}, 1.8 },
        { "pc_void_sphere", "cave_bat", { cave = true }, 2 }, { "pc_lunar_sphere", "moonmoth", { moonisland = true }, 2 } }
    for _, row in ipairs(cases) do
        local _, c = S.sphere(p, row[1]) local target = S.entity(row[2]) target:AddComponent("health")
        target.pal_world_context, target.pal_tame = row[3], true
        H.near(c:CaptureMultiplier(target, require("palcraft/species").Get(row[2])), row[4])
        if row[1] == "pc_void_sphere" or row[1] == "pc_lunar_sphere" then
            H.equal(c:CanCaptureKind(require("palcraft/species").Get(row[2]), p), false)
        end
    end
    p.pal_boss_progress = { stalker_atrium = true, alterguardian_phase3 = true }
    local _, c = S.sphere(p, "pc_void_sphere")
    H.equal(c:CanCaptureKind(require("palcraft/species").Get("cave_bat"), p), true)
    H.equal(c:CanCaptureKind(require("palcraft/species").Get("moonmoth"), p), false)
end)
H.test("T02: throw charges sanity once, captures one target and returns the original ball", function()
    local p = S.player() local ball, c = S.sphere(p)
    local wild = S.entity("pigman", 4) wild:AddComponent("health") wild.components.health:SetPercent(.2)
    H.equal(c:Throw(p, wild), true) H.equal(c:Throw(p, wild), false) H.equal(p.components.sanity.current, 95)
    ball.Transform:SetPosition(4, 0, 0)
    S.roll(0, function() c:Land(false) end)
    H.equal(wild:IsValid(), false) H.near(c.record.health, .2) H.equal(c.record.version, 4)
    H.equal(ball.components.inventoryitem.owner, p)
    c:Land(false) H.equal(p.components.sanity.current, 95)
end)
H.test("T02: failed, distant, invincible, foreign and timed out captures preserve entities", function()
    local p, other = S.player(), S.player("KU_other") local ball, c = S.sphere(p)
    local wild = S.entity("pigman", 50) wild:AddComponent("health")
    H.equal(c:Throw(p, wild), false) H.equal(c:Throw(other, wild), false)
    wild.x = 4 wild.components.health.invincible = true H.equal(c:Throw(p, wild), false)
    wild.components.health.invincible = false H.equal(c:Throw(p, wild), true)
    c:Land(true) H.equal(wild:IsValid(), true) H.equal(c.record, nil) H.equal(ball.components.inventoryitem.owner, p)
end)
H.test("T02: wild shiny roll is exactly one in 200 and never changes stats", function()
    local traits = require("palcraft/pal_traits") local count = 0
    for roll = 1, 200 do
        local d = traits.RollWild("pigman", { random = function(n) return n == 200 and roll or 1 end })
        if d.shiny then count = count + 1 end
    end
    H.equal(count, 1)
    local d = S.data() local before = require("palcraft/pal_growth").GetStats(d)
    d.shiny = true H.near(require("palcraft/pal_growth").GetStats(d).damage, before.damage)
end)
H.test("T02: peaceful adoption succeeds at zero sanity without a random capture roll", function()
    local p = S.player() p.components.sanity.current = 0
    local _, c = S.sphere(p) local wild = S.entity("pigman", 4) wild:AddComponent("health") wild:AddTag("pal_wanderer") wild.pal_camp_visit = true
    S.roll(.999, function() H.equal(c:Adopt(p, wild), true) end)
    H.equal(p.components.sanity.current, 0) H.equal(c.record.career.origin, "adopted") H.equal(wild:IsValid(), false)
end)
H.test("T02: nine slot sphere bag accepts all six balls and rejects nesting and flight", function()
    local params = require("containers").params.pc_sphere_bag
    H.equal(#params.widget.slotpos, 9)
    for id in pairs(tuning.SPHERES) do local ball = S.sphere(nil, id) H.equal(params.itemtestfn(nil, ball), true) end
    local nested = S.item("pc_sphere_bag", false) nested:AddTag("pal_sphere") nested:AddComponent("container")
    H.equal(params.itemtestfn(nil, nested), false)
    local ball = S.sphere() ball._pal_inflight:set(true) H.equal(params.itemtestfn(nil, ball), false)
end)
H.test("T02: release and recall cooldowns persist across a changed shard clock", function()
    local p = S.player() local ball, c = S.sphere(p, nil, S.data(p.userid))
    H.equal(c:Release(p), true)
    local pet = require("palcraft/registry").Pal(c.binding.id)
    H.equal(c:Recall(p, pet), false) S.advance(8) H.equal(c:Recall(p, pet), true)
    local saved = c:OnSave() S.advance(200) c:OnLoad(saved)
    H.equal(c:Release(p), false) S.advance(5) H.equal(c:Release(p), true)
    H.equal(ball:IsValid(), true)
end)
