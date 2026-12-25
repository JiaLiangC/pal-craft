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
