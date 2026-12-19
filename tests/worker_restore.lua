local H = require("harness")
local S = require("support")

local function load(first, member, following)
    S.reset()
    local camp, base = S.base(S.player("owner"), 3)
    if member then base:SetMember("member", true) end
    local pet = S.pet("grassgekko", false)
    local worker, companion = pet.components.pal_worker, pet.components.pal_companion
    local function job()
        worker:OnLoad({version=4, base_id=base.id, followonly=following, plan={role="plant"}})
    end
    local function identity()
        companion:OnLoad({version=4, record=S.data("member", "grassgekko")})
    end
    if first == "worker" then job() identity() else identity() job() end
    S.runTasks(pet)
    S.runTasks(pet)
    H.equal(worker.pending_base_id, nil)
    H.equal(worker.plan.role, "plant")
    H.equal(companion.owner, "member")
    H.equal(pet._pal_followonly:value(), following)
    return camp, base, pet, worker
end

H.test("Worker: station survives either order of deferred v4 owner and job callbacks", function()
    for _, first in ipairs({"worker", "companion"}) do
        local camp, base, pet, worker = load(first, true, false)
        H.equal(worker.base, camp)
        H.equal(base.workers[pet], true)
        H.equal(worker:SetFollowOnly(true), true)
        pet:PushEvent("pal_record_applied")
        H.equal(worker.base, nil)
        H.equal(base.workers[pet], nil)
    end
end)

H.test("Worker: preloaded owners bind once while missing identities expire", function()
    for _, valid in ipairs({true, false}) do
        S.reset()
        local owner = S.player("owner")
        local camp, base = S.base(owner, 3)
        local pet = S.pet("bunnyman", valid and owner or false)
        local worker = pet.components.pal_worker
        worker:OnLoad({version=4, base_id=base.id, followonly=false})
        S.runTasks(pet)
        S.runTasks(pet)
        H.equal(worker.pending_base_id, nil)
        H.equal(worker.base, valid and camp or nil)
        H.equal(base.workers[pet], valid and true or nil)
        if not valid then
            H.equal(pet.components.pal_companion:ApplyRecord(S.data(owner.userid, "bunnyman")), true)
            H.equal(base.workers[pet], nil)
        end
    end
end)

H.test("Worker: revoked members and followers cannot rejoin via a saved station", function()
    for _, following in ipairs({false, true}) do
        local _, base, pet, worker = load("worker", following, following)
        H.equal(worker.base, nil)
        H.equal(base.workers[pet], nil)
        base:SetMember("member", true)
        pet:PushEvent("pal_record_applied")
        H.equal(base.workers[pet], nil)
    end
end)

H.test("Player restore: unbound entities never share a boss cache before userid arrives", function()
    S.reset()
    local progress = require("palcraft/boss_progress")
    local world = TheWorld.components.pal_society.boss_personal
    world[""] = {klaus=9}
    world.alice = {deerclops=2}
    local init
    progress.Install({GLOBAL=_G, AddPlayerPostInit=function(fn) init=fn end})
    local a, b = S.player(""), S.player("")
    init(a)
    init(b)
    a:OnLoad({pc_boss_progress={version=4, bosses={deerclops=1}}})
    b:OnLoad({pc_boss_progress={version=4, bosses={bearger=3}}})
    H.equal(world[""], nil)
    H.equal(a.pal_boss_progress.klaus, nil)
    H.equal(b.pal_boss_progress.deerclops, nil)
    H.equal(b.pal_boss_progress.bearger.count, 3)
    b.userid = nil
    local data = {}
    b:OnSave(data)
    H.equal(data.pc_boss_progress.bosses.bearger.count, 3)
    a.userid, b.userid = "alice", "bob"
    S.runTasks(b)
    S.runTasks(a)
    H.equal(progress.Sync(a).deerclops.count, 2)
    H.equal(progress.Sync(b).bearger.count, 3)
    H.equal(world.alice.bearger, nil)
    H.equal(world.bob.deerclops, nil)
    H.equal(world[""], nil)
end)
