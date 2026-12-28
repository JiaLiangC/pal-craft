local H, S = require("harness"), require("support")
local jobs = require("palcraft/camp_jobs")
local resources = require("palcraft/camp_resources")

local function member(p, base, species)
    local pet = S.pet(species, p)
    local w = pet.components.pal_worker
    w.followonly, w.base = false, base.inst
    base.workers[pet] = true
    return pet, w
end

local function bush(x)
    local plant = S.entity("sapling", x)
    plant.components.pickable = { CanBePicked = function() return true end }
    return plant
end

H.test("Camp: shared index follows item visibility, target removal and replacement scans", function()
    local p = S.player()
    local _, base = S.base(p)
    local _, worker = member(p, base, "rabbit")
    local plant, wood = bush(1), S.item("log")
    base.candidates = { plant, wood }
    local function candidates(role) return resources.Candidates(base, nil, worker, role) end
    H.equal(candidates("gather")[plant], true)
    H.equal(candidates("gather")[wood], nil)
    H.equal(candidates("haul")[wood], true)
    wood:PushEvent("enterlimbo")
    H.equal(candidates("haul")[wood], nil)
    wood:PushEvent("exitlimbo")
    H.equal(candidates("haul")[wood], true)
    plant:Remove()
    H.equal(candidates("auto")[plant], nil)
    base.candidates = { bush(2) }
    H.equal(candidates("auto")[wood], nil)
    wood:PushEvent("exitlimbo")
    H.equal(candidates("auto")[wood], nil)
    resources.Clear(base)
    H.equal(base.resource_index, nil)
end)

H.test("Camp: a hammerable hive remains an apiary, but a revoked hive cannot be harvested", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "bee")
    local hive = S.entity("beebox", 1)
    hive:AddTag("beebox")
    hive:AddComponent("workable")
    hive.components.workable:SetWorkAction(ACTIONS.HAMMER or {})
    hive.components.workable:SetWorkLeft(4)
    hive:AddComponent("pal_storage_owner")
    hive.components.pal_storage_owner.owner = p.userid
    local harvests = 0
    hive.components.harvestable = {
        CanBeHarvested = function() return true end,
        Harvest = function() harvests = harvests + 1 end,
    }
    base.candidates = { hive }
    jobs.Dispatch(base, { [pet] = w })
    H.equal(w.job.kind, "apiary")
    hive.components.pal_storage_owner.owner = "outsider"
    H.equal(w:Complete(), false)
    H.equal(base.reservations[hive], nil)
    H.equal(base:JobFor(pet), nil)
    H.equal(harvests, 0)
    hive.components.pal_storage_owner.owner = p.userid
    jobs.Dispatch(base, { [pet] = w })
    assert(w:Complete())
    H.equal(harvests, 1)
    H.equal(hive.components.workable:GetWorkLeft(), 4)
end)

H.test("Camp: no contribution for zero work; a synchronous replacement cannot be completed by the old hit", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "rocky")
    local function mine()
        local target = S.entity("rock1", 1)
        target:AddComponent("workable")
        target.components.workable:SetWorkAction(ACTIONS.MINE)
        target.components.workable:SetWorkLeft(10)
        return { kind = "mine", target = target, field = true }
    end
    local blocked, first, nextJob = mine(), mine(), mine()
    blocked.target.components.workable.WorkedBy = function() end
    assert(w:Assign(blocked))
    H.equal(w:Complete(), false)
    H.equal(pet.events and pet.events.pal_work_completed, nil)
    local nested
    first.target.components.workable:SetOnWorkCallback(function()
        assert(w:Assign(nextJob))
        nested = w:Complete()
    end)
    assert(w:Assign(first))
    assert(w:Complete())
    H.equal(nested, false)
    H.equal(w.job, nextJob)
    H.equal(nextJob.target.components.workable:GetWorkLeft(), 10)
    assert(w:Complete())
    H.equal(nextJob.target.components.workable:GetWorkLeft(), 10 - w:Level("mine"))
end)

local function reassignDuringWithdrawal(event)
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "otter")
    local box, rod = S.box(p, base), S.item("fishingrod", false)
    rod.components.fishingrod = {}
    rod.components.finiteuses = { GetUses = function() return 10 end }
    assert(box.components.container:GiveItem(rod))
    local pond = S.entity("pond", 5)
    assert(base:Reserve(pond, pet))
    assert(w:Assign({ kind = "fish", target = pond }))
    H.equal(w.job.seed_source, box)
    local replacement = { kind = "haul", target = S.item("log"), field = true }
    local emitter = event == "itemlose" and box or pet
    emitter:ListenForEvent(event, function() assert(w:Assign(replacement)) end)
    H.equal(w:Step(.5), false)
    H.equal(w.job, replacement)
    H.equal(w.work_tool, nil)
    H.equal(rod.components.inventoryitem.owner, box)
    H.equal(base.reservations[pond], nil)
end

H.test("Camp: reassignment during rod withdrawal or receipt returns the tool and preserves the new order", function()
    reassignDuringWithdrawal("itemlose")
    S.reset()
    reassignDuringWithdrawal("itemget")
end)

H.test("Camp: nested payment callbacks cannot purchase a second copy of the same upgrade", function()
    local p = S.player()
    local _, base = S.base(p)
    local inventory = p.components.inventory
    local cost = base:UpgradeQuote(p.userid, "boss").materials
    for id, amount in pairs(cost) do
        assert(inventory:GiveItem(S.item(id, amount)))
        assert(inventory:GiveItem(S.item(id, amount)))
    end
    local nested
    p:ListenForEvent("itemlose", function()
        if nested == nil then
            nested = true
            nested = base:Upgrade(p, "boss", 2)
        end
    end)
    assert(base:Upgrade(p, "boss", 2))
    H.equal(nested, false)
    H.equal(base.level, 2)
    for id, amount in pairs(cost) do H.equal(require("palcraft/items").Count(inventory, id), amount) end
end)

H.test("Camp: shortlist caps route estimates, penalizes detours and preserves hard tiers", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet = member(p, base, "rabbit")
    local probes = 0
    TheWorld.Pathfinder = { IsClear = function(_, x, y, z, tx)
        probes = probes + 1
        return tx ~= 1
    end }
    for i = 9, 1, -1 do base.candidates[i] = bush(i) end
    H.equal(base:JobFor(pet).target, base.candidates[2])
    H.equal(probes, 5)
    H.equal(next(base.reservations), nil)
    local shortlist = {}
    for i, target in ipairs(base.candidates) do jobs.Offer(shortlist, target, "gather", 1, i) end
    jobs.Offer(shortlist, bush(35), "gather", 2, -1000)
    H.equal(#shortlist, 5)
    H.equal(jobs.Rank(base, pet, shortlist).target.x, 35)
end)

H.test("Camp: competing workers preserve the only usable option for a constrained peer", function()
    local p = S.player()
    local _, base = S.base(p)
    local a, wa = member(p, base, "rabbit")
    local b, wb = member(p, base, "rabbit")
    local first, second = bush(1), bush(2)
    base.candidates = { first, second }
    require("palcraft/utility_ai").Failed(wb, second)
    jobs.Dispatch(base, { [a] = wa, [b] = wb })
    H.equal(wa.job.target, second)
    H.equal(wb.job.target, first)
    H.equal(base.reservations[first].pet, b)
    H.equal(base.reservations[second].pet, a)
end)

H.test("Camp: periodic budget rotates past an earlier pet unable to accept a job", function()
    local p = S.player()
    local _, base = S.base(p)
    local a, wa = member(p, base, "rabbit")
    local b, wb = member(p, base, "rabbit")
    local awake = { [a] = wa, [b] = wb }
    base.candidates = { bush(3) }
    require("palcraft/utility_ai").Failed(wa, base.candidates[1])
    jobs.Dispatch(base, awake, 1)
    H.equal(wa.job, nil)
    H.equal(wb.job, nil)
    jobs.Dispatch(base, awake, 1)
    H.equal(wb.job.target, base.candidates[1])
end)

H.test("Camp: one unit of remaining demand only issues one ticket, never credits stock", function()
    local p = S.player()
    local _, base = S.base(p)
    base.production_targets.rocks = 1
    local awake = {}
    for i = 1, 2 do
        local pet, worker = member(p, base, "rocky")
        awake[pet] = worker
        local rock = S.entity("pc_pal_vein", i * 4)
        rock:AddComponent("workable")
        rock.components.workable:SetWorkAction(ACTIONS.MINE)
        rock.components.workable:SetWorkLeft(3)
        base.candidates[i] = rock
    end
    jobs.Dispatch(base, awake)
    jobs.Dispatch(base, awake)
    local count = 0
    for _, w in pairs(awake) do if w.job then count = count + 1 end end
    H.equal(count, 1)
    H.equal(base:ProductRoom("rocks"), 1)
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 0)
end)

H.test("Camp: tagged pack stock replaces its ticket without counting private items or expired claims", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "beefalo")
    if not pet.components.container then pet:AddComponent("container") end
    local pack = pet.components.container
    local parcel, personal = S.item("rocks", 3), S.item("rocks", 5)
    assert(pack:GiveItem(parcel) and pack:GiveItem(personal))
    personal._alife_route = "other"
    w.job = { production_base=base.id, production_goal="rocks", target=S.entity("rock1") }
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 49)
    parcel._alife_route = pet.components.pal_genetics.id
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 47)
    H.equal(require("palcraft/logistics").Stock(base, "rocks"), 0)
    parcel._alife_route, w.job.leased = nil, true
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 50)
end)

H.test("Camp: an older delivery waits ahead of a lower-GUID hauler returning to a freed bay", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p, base, nil, 6)
    local awake, workers = {}, {}
    for i = 1, 3 do
        local pet, w = member(p, base, "beefalo")
        assert(pet.components.inventory:GiveItem(S.item("log")))
        awake[pet], workers[i] = w, w
    end
    jobs.Dispatch(base, awake, 1)
    H.equal(workers[1].job.target, box)
    H.equal(workers[2].job.target, box)
    H.equal(workers[3].job, nil)
    H.equal(workers[3].status_text:find("排队") ~= nil, true)
    H.equal(workers[3].fix_action, nil)
    workers[3].plan = { destination = require("palcraft/logistics").ID(box) }
    local _, reason = base:StorageFor(workers[3]:Cargo(), workers[3].inst)
    H.equal(reason, workers[3].status_text)
    H.equal(base.reservations[box], nil)
    workers[1]:CancelJob()
    jobs.Dispatch(base, awake, 1)
    H.equal(workers[3].job.target, box)
    H.equal(workers[1].job, nil)
    H.equal(workers[1]:CargoCount(), 1)
end)
