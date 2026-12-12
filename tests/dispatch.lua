local H = require("harness")
local S = require("support")

local function world(fn)
    S.reset()
    for _, name in ipairs({ "components/pal_base_terminal", "components/pal_career", "components/pal_workplace", "components/pal_worker", "palcraft/management" }) do package.loaded[name] = nil end
    local oldsim, oldactions = TheSim, ACTIONS
    local found = {}
    TheSim = { FindEntities = function() return found end }
    ACTIONS = { CHOP = {}, MINE = {} }
    STRINGS = { NAMES = {} }
    local owner = S.player()
    AllPlayers = { owner }
    local base = S.entity("pc_dark_terminal")
    base._pal_mode = { set = function() end }
    local terminal = require("components/pal_base_terminal")(base)
    base.components.pal_base_terminal, terminal.owner = terminal, owner.userid
    local pet = S.pet()
    pet.pal_species = require("palcraft/species").Get("pigman")
    pet.components.pal_companion.owner = owner.userid
    require("palcraft/registry").IndexOwner(pet, owner.userid)
    pet.components.pal_genetics = require("components/pal_genetics")(pet)
    pet.components.pal_sanity = require("components/pal_sanity")(pet)
    pet.components.pal_career = require("components/pal_career")(pet)
    pet.components.pal_career.profile.personality = "hardy"
    pet.components.pal_worker = require("components/pal_worker")(pet)
    pet.components.inventory = { itemslots = {} }
    local ok, err = pcall(fn, terminal, owner, pet, found)
    TheSim, ACTIONS = oldsim, oldactions
    if not ok then error(err) end
end

local function tree(x, stage)
    local inst = S.entity("evergreen", x)
    inst.tags.tree, inst.tags.CHOP_workable = true, true
    inst.components.growable = { stage = stage or 3, stages = {{name = "short"}, {name = "normal"}, {name = "tall"}} }
    inst.components.workable = { CanBeWorked = function() return true end,
        GetWorkAction = function() return ACTIONS.CHOP end,
        WorkedBy = function() inst.hits = (inst.hits or 0) + 1 end }
    return inst
end

H.test("direct role assignment dispatches without a post and survives profile cleaning", function()
    world(function(base, owner, pet, found)
        local target = tree(5)
        found[1] = target
        local management = require("palcraft/management")
        local id = pet.components.pal_career.profile.id
        local snap = management.Handle(owner, base.id, "duty_only", id, "chop")
        H.equal(pet.components.pal_worker.job.target, target)
        H.equal(snap.pals[1].duty.role, "chop")
        H.equal(snap.pals[1].duty.task, "伐木")
        H.equal(snap.pals[1].duty.target, "evergreen")
        H.equal(#snap.stations, 0)
        H.equal(require("palcraft/career_data").Clean(pet.components.pal_career.profile).duty_role, "chop")
        H.equal(pet.components.pal_career:JobAllowed("haul", S.entity("rocks")), false)
        H.equal(pet.components.pal_career:JobAllowed("haul", S.entity("log")), true)
        management.Handle(owner, base.id, "duty_prefer", id, "chop")
        H.equal(pet.components.pal_career:JobAllowed("haul", S.entity("rocks")), true)
        management.Handle(owner, base.id, "duty_only", id, "cool")
        H.equal(pet.components.pal_career.profile.duty_role, "chop")
        management.Handle(owner, base.id, "duty_auto", id, "")
        H.equal(pet.components.pal_career.profile.duty_role, nil)
    end)
end)

H.test("forestry checks maturity, protection, range and target again at execution", function()
    world(function(base, _, pet, found)
        local forestry = require("palcraft/forestry")
        local target = tree(8)
        found[1] = target
        base:Scan()
        pet.components.pal_worker.base = base.inst
        base.workers[pet] = true
        H.equal(forestry.Allowed(base, pet, target), true)
        target.components.growable.stage = 1
        H.equal(select(2, forestry.Allowed(base, pet, target)), "sapling")
        target.components.growable.stage = 3
        local post = S.entity("pc_pal_workpost", 8)
        post.components.pal_workplace = require("components/pal_workplace")(post)
        local zone = post.components.pal_workplace
        zone.base, zone.role, zone.configurable, zone.forest_mode = base.id, "chop", true, "protect"
        H.equal(select(2, forestry.Allowed(base, pet, target)), "protected")
        pet.components.pal_worker:Assign({kind = "chop", target = target})
        pet.components.pal_worker:Complete()
        H.equal(target.hits, nil)
        H.equal(pet.components.pal_career.status, "protected")
        zone.forest_mode = "work"
        H.equal(zone:SetRadius(5), true)
        H.equal(zone:SetRadius(99), false)
        zone:Assign(pet)
        target.x = 30
        H.equal(select(2, forestry.Allowed(base, pet, target)), "out_of_zone")
        local saved = zone:OnSave()
        zone:OnLoad(saved)
        H.equal(zone.radius_tiles, 5)
        H.equal(zone.forest_mode, "work")
        target.x = 8
        local chest = S.entity("treasurechest")
        chest.components.container = {slots = {}}
        for i = 1, 40 do chest.components.container.slots[i] = S.entity("log") end
        found[2] = chest
        base:Scan()
        base.wood_target = 40
        H.equal(select(2, forestry.Allowed(base, pet, target)), "wood_target")
        base.wood_target = 0
        H.equal(forestry.Allowed(base, pet, target), true)
    end)
end)

H.test("replanting requires a real matching seed and native valid planting ground", function()
    world(function(base, _, pet, found)
        local forestry = require("palcraft/forestry")
        local chest = S.entity("pc_pal_supply_crate")
        chest.components.pal_supply = { owner = base.owner }
        chest.components.container = { slots = {} }
        found[1] = chest
        base:Scan()
        H.equal(forestry.Replant(base, pet, "evergreen", 0, 0), false)
        local seed = S.entity("pinecone")
        local valid = false
        seed.components.deployable = { CanDeploy = function() return valid end,
            Deploy = function() seed:Remove() return true end }
        chest.components.container.slots[1] = seed
        H.equal(forestry.Replant(base, pet, "evergreen", 0, 0), false)
        H.equal(seed:IsValid(), true)
        valid = true
        H.equal(forestry.Replant(base, pet, "evergreen", 0, 0), true)
        H.equal(seed:IsValid(), false)
        H.equal(forestry.Replant(base, pet, "evergreen", 0, 0), false)
        H.equal(pet.components.pal_career.profile.totals.materials_consumed, 1)
    end)
end)

H.test("nearby clutter cannot evict all trees and locator excludes other owners", function()
    world(function(base, owner, pet, found)
        for i = 1, 200 do found[i] = S.entity("twigs", 1) end
        found[201] = tree(15)
        base:Scan()
        local has_tree = false
        for _, target in ipairs(base.candidates) do if target == found[201] then has_tree = true end end
        H.equal(has_tree, true)
        pet.x = base.radius + 20
        local other = S.pet()
        other.components.pal_companion.owner = "KU_other"
        require("palcraft/registry").IndexOwner(other, "KU_other")
        local snapshot = require("palcraft/locator").Snapshot(owner)
        H.equal(#snapshot, 1)
        H.equal(snapshot[1].id, pet.components.pal_career.profile.id)
        H.equal(snapshot[1].distance, (base.radius + 20) / 4)
        pet.components.health.currenthealth = 0
        H.equal(#require("palcraft/locator").Snapshot(owner), 0)
    end)
end)
