local H = require("harness")
local S = require("support")
local Archive = require("components/pal_archive")

local function setup(count)
    S.reset()
    local box, owner = S.entity("pc_pal_archive"), S.player()
    local archive = Archive(box)
    box.components.pal_archive = archive
    box:PushEvent("onbuilt", { builder = owner })
    owner.components.inventory.CanAcceptCount = function(self) return self.full and 0 or 1 end
    for i = 1, count or 1 do
        local item, capture = S.sphere(owner)
        item.prefab = "pc_ancient_sphere"
        local data = S.data()
        data.version, data.traits = 3, { "nimble", "planar" }
        data.career = require("palcraft/career_data").New(data.species)
        data.career.nickname = "豆苗" .. i
        data.bond = { version = 1, xp = 510, trust = 80, tool = "pc_work_gear", charm = "pc_shadow_medal" }
        data.hunger, data.sanity, data.overwork, data.shadow_risk = 72, 10, 1.75, true
        capture:SetRecord(data)
    end
    SpawnPrefab = function(prefab)
        local item = S.sphere()
        item.prefab = prefab
        return item
    end
    return archive, owner
end

H.test("archive conserves the sphere, equipment and risk across save, lock and retrieval", function()
    local box, owner = setup()
    local key = box:Snapshot(owner).entries[1].id
    H.equal(box:Act(owner, "deposit", key), true)
    H.equal(box:Act(owner, "deposit", key), false)
    H.equal(box:IsEmpty(), false)
    local stored = box:Snapshot(owner).entries[1]
    H.equal(stored.stored, true)
    H.equal(box:Act(owner, "favorite", stored.id), true)
    H.equal(box:Act(owner, "lock", stored.id), true)
    local reloaded = Archive(S.entity("pc_pal_archive"))
    reloaded:OnLoad(box:OnSave())
    H.equal(reloaded:Snapshot(owner).entries[1].favorite, true)
    H.equal(reloaded:Act(owner, "withdraw", stored.id), false)
    H.equal(reloaded:Act(owner, "unlock", stored.id), true)
    owner.components.inventory.full = true
    H.equal(reloaded:Act(owner, "withdraw", stored.id), false)
    H.equal(#reloaded.entries, 1)
    owner.components.inventory.full = false
    H.equal(reloaded:Act(owner, "withdraw", stored.id), true)
    H.equal(reloaded:Act(owner, "withdraw", stored.id), false)
    H.equal(reloaded:IsEmpty(), true)
    local balls = 0
    for item in pairs(owner.components.inventory.items) do
        if item.components.pal_capture then
            balls = balls + 1
            local data = item.components.pal_capture.record
            H.equal(item.prefab, "pc_ancient_sphere")
            H.equal(data.career.nickname, "豆苗1")
            H.equal(data.bond.charm, "pc_shadow_medal")
            H.equal(data.bond.tool, "pc_work_gear")
            H.equal(data.bond.xp, 510)
            H.equal(data.bond.trust, 80)
            H.equal(data.overwork, 1.75)
            H.equal(data.shadow_risk, true)
            H.equal(data.hunger, 72)
            H.equal(data.sanity, 10)
            H.equal(data.traits[2], "planar")
        end
    end
    H.equal(balls, 1)
end)

H.test("archive rejects strangers, ghosts, distant owners, empty and foreign spheres", function()
    local box, owner = setup()
    local stranger = S.player("KU_other")
    local key = box:Snapshot(owner).entries[1].id
    H.equal(box:Snapshot(stranger).closed, true)
    H.equal(box:Act(stranger, "deposit", key), false)
    owner.tags.playerghost = true
    H.equal(box:Act(owner, "deposit", key), false)
    owner.tags.playerghost = nil
    owner.x = 7
    H.equal(box:Act(owner, "deposit", key), false)
    owner.x = 0
    local ball, capture = S.sphere(owner)
    H.equal(box:Act(owner, "deposit", "bag-" .. ball.GUID), false)
    capture:SetRecord(S.data(stranger.userid))
    H.equal(box:Act(owner, "deposit", "bag-" .. ball.GUID), false)
    H.equal(box:Act(owner, "deposit", key), true)
    H.equal(box:Act(stranger, "withdraw", box.entries[1].id), false)
    H.equal(#box.entries, 1)
    H.equal(ball:IsValid(), true)
end)

H.test("archive preserves incompatible saves and handles failed native delivery", function()
    local box, owner = setup(2)
    local list = box:Snapshot(owner).entries
    box.capacity = 1
    H.equal(box:Act(owner, "deposit", list[1].id), true)
    H.equal(box:Act(owner, "deposit", list[2].id), false)
    local key = box.entries[1].id
    local spawned
    owner.components.inventory.GiveItem = function(_, item) spawned = item return false end
    H.equal(box:Act(owner, "withdraw", key), false)
    H.equal(spawned:IsValid(), false)
    H.equal(#box.entries, 1)
    box.entries[1].record.version = 999
    H.equal(box:Act(owner, "withdraw", key), false)
    H.equal(box:OnSave().entries[1].record.version, 999)
    local future = { version = 99, entries = { "future" } }
    box:OnLoad(future)
    H.equal(box:OnSave(), future)
    H.equal(box:IsEmpty(), false)
    local snapshot = box:Snapshot(owner)
    H.equal(snapshot.blocked, true)
    local ok, reason = box:Act(owner, "withdraw", key)
    H.equal(ok, false)
    H.equal(reason, snapshot.message)
end)

H.test("archive browser paginates, sorts, and searches nickname, species and tags", function()
    local box, owner = setup(14)
    local list = box:Snapshot(owner).entries
    local index = require("screens/pcarchiveindex")
    local page, number, pages, count = index.Page(list, "all", "date", "", 2)
    H.equal(number, 2)
    H.equal(pages, 2)
    H.equal(count, 14)
    H.equal(#page, 2)
    H.equal(#index.Page(list, "bag", "name", "豆苗14", 1), 1)
    H.equal(#index.Page(list, "all", "date", "草蜥蜴", 1), 12)
    H.equal(#index.Page(list, "all", "date", "%", 1), 0)
    list[4].favorite, list[4].locked, list[4].health = true, true, 5
    H.equal(index.Page(list, "favorite", "date", "", 1)[1], list[4])
    H.equal(index.Page(list, "locked", "date", "", 1)[1], list[4])
    H.equal(index.Page(list, "all", "health", "", 1)[1], list[4])
end)
