local H = require("harness")
local S = require("support")

local function world()
    S.reset()
    for _, name in ipairs({ "pal_base_terminal", "pal_worker", "pal_career", "pal_workplace" }) do
        package.loaded["components/" .. name] = nil
    end
    local home = S.entity("pc_dark_terminal")
    home._pal_mode = {set = function() end}
    local base = require("components/pal_base_terminal")(home)
    home.components.pal_base_terminal, base.owner = base, "KU_staff"
    local pet = S.pet()
    pet.pal_species = require("palcraft/species").Get("pigman")
    pet.entity = { SetCanSleep = function(_, value) pet.can_sleep = value end }
    pet.components.pal_companion.owner = base.owner
    pet.components.pal_genetics = require("components/pal_genetics")(pet)
    pet.components.pal_sanity = require("components/pal_sanity")(pet)
    pet.components.pal_career = require("components/pal_career")(pet)
    pet.components.pal_career.profile.personality = "hardy"
    local worker = require("components/pal_worker")(pet)
    pet.components.pal_worker = worker
    base.workers[pet], worker.base = true, home
    pet.components.locomotor = {
        Stop = function() pet.destination = nil end,
        GoToPoint = function(_, pos) pet.destination = pos end,
    }
    pet.components.inventory = {
        itemslots = {},
        GiveItem = function(self, item)
            self.itemslots[1], item.components.inventoryitem.owner = item, pet
            return true
        end,
        RemoveItem = function(self, item)
            self.itemslots[1], item.components.inventoryitem.owner = nil, nil
            return item
        end,
    }
    return base, pet, worker
end

H.test("switching and clearing work areas preserves personal duties", function()
    local base, pet = world()
    local function sign()
        local post = S.entity("pc_pal_workpost")
        local zone = require("components/pal_workplace")(post)
        post.components.pal_workplace, zone.base = zone, base.id
        return zone
    end
    local first, second = sign(), sign()
    local career = pet.components.pal_career
    H.equal(career:SetDuty("chop", "prefer"), true)
    H.equal(first:Assign(pet, false), true)
    H.equal(career:DutySnapshot().mode, "prefer")
    H.equal(career:SetDuty("haul", "only"), true)
    H.equal(career:GetStation(), first.inst)
    H.equal(#first.haulers, 1)
    H.equal(second:Assign(pet, false), true)
    H.equal(#first.haulers, 0)
    H.equal(#first.primary, 0)
    H.equal(#second.haulers, 1)
    H.equal(career:SetDuty(nil, "auto"), true)
    H.equal(career:GetStation(), second.inst)
    H.equal(#second.haulers, 0)
    H.equal(career:SetDuty("chop", "only"), true)
    H.equal(career:ClearArea(), true)
    H.equal(career:GetStation(), nil)
    H.equal(#second.primary, 0)
    H.equal(career.profile.duty_role, "chop")
    H.equal(career.profile.duty_mode, "only")
end)

H.test("field workers restore their own terminal beyond its radius and return to standby", function()
    local base, pet, worker = world()
    pet.tasks, pet.x = {}, base.radius + 200
    local saved = worker:OnSave()
    H.equal(saved.base_id, base.id)
    worker.base, base.workers[pet] = nil, nil
    worker:OnLoad(saved)
    H.equal(worker.pending_base_id, base.id)
    S.runTasks(pet)
    H.equal(worker.base, base.inst)
    H.equal(base.workers[pet], true)
    H.equal(pet.can_sleep, false)
    H.equal(worker:ReturnHome(), true)
    H.equal(worker:CanWork(), false)
    worker:HoldStep()
    H.equal(pet.destination.x, base.inst.x)
    pet.x = base.inst.x
    worker:HoldStep()
    H.equal(worker.standby, true)
    H.equal(pet.can_sleep, true)
    worker:SetStandby(false)
    H.equal(worker:CanWork(), true)
    H.equal(pet.can_sleep, false)
end)

H.test("rejected and partly accepted stacks stay on the carrier; only deliveries count", function()
    local base, pet, worker = world()
    local chest = S.entity("treasurechest")
    local log = S.entity("log")
    log.components.inventoryitem = { canbepickedup = true }
    local amount = 4
    log.components.stackable = { StackSize = function() return amount end }
    H.equal(worker:Pickup(log), true)
    H.equal(worker:CanBatch(), true)
    H.equal(worker:LoadCount(), 4)
    chest.components.container = { slots = {}, GiveItem = function() return false end }
    worker:Assign({ kind = "deliver", target = chest })
    worker:Complete()
    H.equal(worker:Cargo(), log)
    H.equal(pet.components.pal_career.profile.totals.transported, 0)
    chest.components.container.GiveItem = function() amount = 2 return false end
    worker:Assign({ kind = "deliver", target = chest })
    worker:Complete()
    H.equal(worker:LoadCount(), 2)
    H.equal(pet.components.pal_career.profile.totals.transported, 2)
    H.equal(base.ledger[1].received.log, 2)
end)

H.test("hungry worker ignores a nearer empty feeder and travels to an edible meal", function()
    local base, pet, worker = world()
    local function feeder(x, food)
        local feeder = S.entity("pc_pal_feeder", x)
        feeder.components.pal_supply = { owner = base.owner }
        feeder.components.pal_feeder = {}
        feeder.components.container = { slots = {food} }
        base.candidates[#base.candidates + 1] = feeder
    end
    pet.components.pal_sanity.hunger = 10
    pet.components.pal_sanity.FoodValues = function(_, food)
        return food.prefab == "meat" and { hunger = 20, sanity = 0 } or nil
    end
    feeder(1)
    feeder(3, S.entity("rocks"))
    feeder(17, S.entity("meat"))
    H.equal(worker:RecoveryStep(), true)
    H.equal(pet.destination.x, 17)
    H.equal(pet.components.pal_career.status, "food")
end)

H.test("field forestry fetches an authorized seed, finishes the tree and clears only its fresh stump", function()
    local base, pet, worker = world()
    local actions = ACTIONS
    ACTIONS = { CHOP = {}, DIG = {} }
    local forestry = require("palcraft/forestry")
    local tree = S.entity("evergreen", 10)
    tree.tags.tree = true
    tree.components.growable = { stage = 3 }
    local hits = 0
    tree.components.workable = {
        GetWorkAction = function() return tree.tags.stump and ACTIONS.DIG or ACTIONS.CHOP end,
        CanBeWorked = function() return true end,
        GetWorkLeft = function() return 1 end,
        WorkedBy = function()
            hits = hits + 1
            if hits == 2 then tree.tags.stump = true elseif hits == 3 then tree:Remove() end
        end,
    }
    local crate = S.entity("pc_pal_supply_crate", 1)
    local seed = S.entity("pinecone")
    crate.components.pal_storage_owner = { owner = base.owner, auto = true, reserve = 1 }
    crate.components.container = { slots = {seed} }
    seed.components.inventoryitem = { owner = crate, RemoveFromOwner = function(self)
        if self.owner == crate then crate.components.container.slots = {}
        else pet.components.inventory:RemoveItem(seed, true) end
        self.owner = nil
        return seed
    end }
    seed.components.deployable = { CanDeploy = function() return true end, Deploy = function() seed:Remove() return true end }
    base.candidates = { crate, tree }
    H.equal(forestry.FetchSeed(base, pet, crate, tree), false)
    crate.components.pal_storage_owner.reserve = 0
    worker:Assign({kind = "chop", target = tree})
    H.equal(worker.job.tree_source, crate)
    H.equal(forestry.FetchSeed(base, pet, crate, tree), true)
    H.equal(worker:Cargo(), nil)
    pet.x = tree.x
    H.equal(worker:Complete(), true)
    H.equal(worker.job.target, tree)
    H.equal(worker:Cargo(), nil)
    worker:Complete()
    H.equal(hits, 3)
    H.equal(tree:IsValid(), false)
    H.equal(seed:IsValid(), false)
    H.equal(base.ledger[1].used.pinecone, 1)
    ACTIONS = actions
end)
