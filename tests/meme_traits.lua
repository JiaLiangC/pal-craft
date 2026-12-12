local H = require("harness")
local S = require("support")
local traits = require("palcraft/traits")

local function employee(ids)
    S.reset()
    local inst = S.entity("pc_grassgekko")
    inst.pal_species = require("palcraft/species").Get("grassgekko")
    inst.components.pal_genetics = require("components/pal_genetics")(inst)
    inst.components.pal_genetics.traits = ids
    inst.components.pal_career = { profile = { liked_meal = false, meal_age = 0 }, nearby = 0,
        GetHome = function() return nil end, GetStation = function() return nil end,
        Buddy = function() return nil end, WorkWindow = function() return false end }
    return inst
end

H.test("the expanded pool contains 56 compatible traits and still accepts only four slots", function()
    local count = 0
    for _ in pairs(traits.Pool) do count = count + 1 end
    H.equal(count, 56)
    H.equal(#traits.Clean({ "one_person_company", "electronic_pickles", "inherited_wrench", "night_owl" }), 4)
    H.equal(traits.Clean({ "one_person_company", "electronic_pickles", "inherited_wrench", "night_owl", "picky" }), nil)
end)

H.test("solo work and favorite meal conditions change output when the actual state changes", function()
    local inst = employee({ "one_person_company", "electronic_pickles" })
    local effects = require("palcraft/trait_effects")
    H.near(effects.Multiplier(inst, "work_when"), 1.2 * 0.95)
    inst.components.pal_career.profile.liked_meal = true
    H.near(effects.Multiplier(inst, "work_when"), 1.2 * 1.1)
    inst.components.pal_career.nearby = 2
    H.near(effects.Multiplier(inst, "work_when"), 0.85 * 1.1)
end)

H.test("a fixed workplace condition follows distance instead of a permanent bonus", function()
    local inst = employee({ "welded_to_desk" })
    local station = S.entity("pc_pal_workpost", 10)
    inst.components.pal_career.GetStation = function() return station end
    local effects = require("palcraft/trait_effects")
    H.near(effects.Multiplier(inst, "work_when"), 0.9)
    station.x = 3
    H.near(effects.Multiplier(inst, "work_when"), 1.2)
end)

H.test("combat trait stacking is capped and supply still reduces the result", function()
    local inst = employee({ "offshift_hero", "rather_fight", "contrast_specialist" })
    inst.components.pal_sanity = { hunger = 100, CanAct = function() return true end, IsShadow = function() return false end }
    inst.components.pal_upkeep = { Efficiency = function() return 0.8 end }
    inst.components.combat = { SetDefaultDamage = function(self, amount) self.damage = amount end }
    inst.components.pal_worker = require("components/pal_worker")(inst)
    inst.components.pal_worker:UpdateAura()
    H.near(inst.components.combat.damage, inst.pal_species.damage * 1.35 * 0.8)
end)
