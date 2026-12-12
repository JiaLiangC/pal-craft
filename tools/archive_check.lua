-- Dedicated console, disposable world only: dofile("../mods/pal-craft/tools/archive_check.lua")
assert(TheWorld and TheWorld.ismastersim, "server world required")
local created = {}
local function track(inst)
    assert(inst, "spawn failed")
    created[#created + 1] = inst
    return inst
end
local portal = TheSim:FindFirstEntityWithTag("multiplayer_portal")
local point = portal and portal:GetPosition() or Vector3(0, 0, 0)
local function spawn(name)
    local inst = track(SpawnPrefab(name))
    inst.Transform:SetPosition(point.x + 5, 0, point.z + 5)
    return inst
end

local ok, err = pcall(function()
    local player = spawn("wilson")
    player.userid = "KU_archive_test"
    local chest = spawn("pc_pal_archive")
    chest:PushEvent("onbuilt", { builder = player })
    local archive = chest.components.pal_archive
    local data = require("palcraft/record").Validate({ version = 3, owner = player.userid,
        health = 0.48, hunger = 70, sanity = 41, tail = true, species = "rabbit",
        traits = { "nimble", "planar" }, career = require("palcraft/career_data").New("rabbit"),
        overwork = 1.42, shadow_risk = true,
        bond = { version = 1, xp = 231, trust = 72, tool = "pc_work_gear", charm = "pc_copper_bell" } })
    local ball = spawn("pc_ancient_sphere")
    ball.components.pal_capture:SetRecord(assert(data))
    assert(player.components.inventory:GiveItem(ball))
    local key = assert(archive:Snapshot(player).entries[1]).id
    assert(archive:Act(player, "deposit", key))
    assert(not ball:IsValid() and not archive:Act(player, "deposit", key), "duplicate deposit")
    local entry = archive:Snapshot(player).entries[1]
    assert(archive:Act(player, "favorite", entry.id))
    assert(archive:Act(player, "lock", entry.id))
    local saved = chest:GetSaveRecord()
    chest:Remove()
    local restored = track(SpawnSaveRecord(saved)).components.pal_archive
    local current = restored:Snapshot(player).entries[1]
    assert(current.id == entry.id and current.favorite and current.locked and not restored:IsEmpty(), "lost archive state")
    assert(not restored:Act(player, "withdraw", entry.id), "ignored lock")
    player.Transform:SetPosition(point.x + 20, 0, point.z + 5)
    assert(not restored:Act(player, "unlock", entry.id), "remote unlock")
    player.Transform:SetPosition(point.x + 5, 0, point.z + 5)
    assert(restored:Act(player, "unlock", entry.id))
    assert(restored:Act(player, "withdraw", entry.id))
    assert(restored:IsEmpty() and not restored:Act(player, "withdraw", entry.id), "duplicate withdrawal")
    local count = 0
    for _, item in pairs(player.components.inventory.itemslots) do
        if item.components.pal_capture then
            count = count + 1
            local raw = item.components.pal_capture.record
            assert(item.prefab == "pc_ancient_sphere" and raw.career.id == data.career.id, "wrong sphere")
            assert(raw.bond.tool == data.bond.tool and raw.bond.charm == data.bond.charm
                and raw.bond.xp == data.bond.xp and raw.bond.trust == data.bond.trust, "gear or bond changed")
            assert(raw.overwork == data.overwork and raw.shadow_risk and raw.health == data.health, "needs changed")
            track(item)
        end
    end
    assert(count == 1, "wrong sphere count")
end)
for i = #created, 1, -1 do
    if created[i]:IsValid() then created[i]:Remove() end
end
print("[Pal-Craft Archive QA]", ok and "PASS" or "FAIL", err or "deposit, save, permission, lock, retrieval")
